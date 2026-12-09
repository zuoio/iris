part of 'providers.dart';

abstract interface class ProviderVault {
  Future<String?> read(String ref);
  Future<void> write(String ref, String value);
  Future<void> delete(String ref);
}

class _SecureVault implements ProviderVault {
  static const storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  @override
  Future<String?> read(String ref) => storage.read(key: ref);
  @override
  Future<void> write(String ref, String value) =>
      storage.write(key: ref, value: value);
  @override
  Future<void> delete(String ref) => storage.delete(key: ref);
}

class ProviderService {
  ProviderService(
    this.store, {
    @visibleForTesting bool allowLoopbackHttp = false,
    @visibleForTesting ProviderVault? vault,
  }) : _loopback = !kReleaseMode && allowLoopbackHttp,
       _vault = vault ?? _SecureVault();
  final IrisStore store;
  final bool _loopback;
  final ProviderVault _vault;
  static const _bucket = 'providers', _refs = 'providerKeyRefs';
  static final _writes = Expando<Future<void>>();
  List<ProviderConfig> get entries =>
      store.all(_bucket).map(ProviderConfig._).toList(growable: false);
  ProviderConfig _get(String id) {
    final row = store.get(_bucket, id);
    if (row == null) throw const GenerationFailure('providerUnavailable');
    return ProviderConfig._(row);
  }

  Future<T> _write<T>(Future<T> Function() operation) {
    final next = (_writes[store] ?? Future<void>.value()).then((_) async {
      try {
        return await operation();
      } on GenerationFailure {
        rethrow;
      } catch (_) {
        throw const GenerationFailure('configurationWrite');
      }
    });
    _writes[store] = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  bool _allowed(Uri uri) =>
      uri.hasAuthority &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !uri.authority.contains('@') &&
      !uri.hasFragment &&
      (uri.scheme == 'https' ||
          (_loopback &&
              uri.scheme == 'http' &&
              (uri.host == 'localhost' ||
                  (InternetAddress.tryParse(uri.host)?.isLoopback ?? false))));
  String normalizeBaseUrl(String input) {
    try {
      final raw = input.trim();
      final uri = Uri.parse(raw);
      if (raw.length <= 1000 &&
          !RegExp(r'[\s\\]').hasMatch(raw) &&
          _allowed(uri) &&
          !uri.hasQuery &&
          uri.port > 0 &&
          uri.port <= 65535) {
        return uri
            .normalizePath()
            .toString()
            .replaceFirst(RegExp(r'/+$'), '')
            .replaceFirst(RegExp(r'/images/(generations|edits)$'), '')
            .replaceFirst(RegExp(r'/+$'), '');
      }
    } on FormatException {
      /* Return a redacted validation failure. */
    }
    throw const GenerationFailure('baseUrl');
  }

  /// Origin eligibility only; secure storage may still be locked or missing.
  bool canReuseKey(ProviderConfig? provider, String baseUrl) =>
      _reusableRef(provider, baseUrl) != null;

  String? _reusableRef(ProviderConfig? provider, String baseUrl) {
    if (provider == null || !provider.hasApiKey) return null;
    try {
      return Uri.parse(normalizeBaseUrl(provider.baseUrl)).origin ==
              Uri.parse(normalizeBaseUrl(baseUrl)).origin
          ? provider._keyRef
          : null;
    } on GenerationFailure {
      return null;
    }
  }

  String _checkedKey(String raw) {
    final key = raw.trim();
    if (key.isEmpty || key.toLowerCase() == 'bearer') {
      throw const GenerationFailure('keyRequired');
    }
    if (key.length > 4096 || RegExp(r'[^\x20-\x7e]').hasMatch(key)) {
      throw const GenerationFailure('keyFormat');
    }
    return key;
  }

  Future<String> _read(String? ref) async {
    if (ref == null) throw const GenerationFailure('keyRequired');
    final String? key;
    try {
      key = await _vault.read(ref);
    } catch (_) {
      throw const GenerationFailure('credentialUnavailable');
    }
    if (key == null) throw const GenerationFailure('credentialUnavailable');
    return _checkedKey(key);
  }

  // Journal only random handles. A crash before or after the metadata switch
  // leaves the committed credential intact and unused handles discoverable.
  Future<void> _collect() async {
    final active = entries.map((p) => p._keyRef).toSet();
    for (final row in store.all(_refs)) {
      final ref = row['id'] as String;
      if (!active.contains(ref)) {
        try {
          await _vault.delete(ref);
          await store.remove(_refs, ref);
        } catch (_) {
          /* Retry journaled cleanup on the next edit or startup sweep. */
        }
      }
    }
  }

  Future<void> cleanUnusedCredentials() => _write(_collect);
  Future<ProviderConfig> save({
    String? id,
    required String name,
    required String baseUrl,
    required List<String> models,
    Map<String, String> labels = const {},
    bool enabled = true,
    String apiKey = '',
    String editField = 'image[]',
    int timeoutSeconds = 300,
    int? rpm,
  }) => _write(() async {
    final old = id == null ? null : _get(id);
    final normalized = normalizeBaseUrl(baseUrl);
    final title = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (title.isEmpty || title.length > 60) {
      throw const GenerationFailure('providerName');
    }
    if (entries.any(
      (p) => p.id != id && p.name.toLowerCase() == title.toLowerCase(),
    )) {
      throw const GenerationFailure('duplicateName');
    }
    if (old == null && entries.length >= 20) {
      throw const GenerationFailure('providerLimit');
    }
    if (models.isEmpty || models.length > 30) {
      throw const GenerationFailure('models');
    }
    final ids = <String>{};
    for (final raw in models) {
      final id = _modelId(raw);
      if (id == null || !ids.add(id)) throw const GenerationFailure('models');
    }
    final names = {
      for (final m in ids)
        if ((labels[m]?.trim() ?? '').isNotEmpty) m: labels[m]!.trim(),
    };
    if (names.values.any((name) => name.length > 80)) {
      throw const GenerationFailure('models');
    }
    final field = _checkedField(editField);
    if (timeoutSeconds < 1 || timeoutSeconds > 900) {
      throw const GenerationFailure('timeoutSetting');
    }
    final limit = rpm ?? old?.rpm ?? defaultProviderRpm;
    if (limit < 1 || limit > maxProviderRpm) {
      throw const GenerationFailure('rpmSetting');
    }
    final providerId = id ?? _token();
    final String ref;
    try {
      if (apiKey.trim().isEmpty) {
        ref =
            _reusableRef(old, normalized) ??
            (throw const GenerationFailure('keyRequired'));
        await _read(ref);
      } else {
        final key = _checkedKey(apiKey);
        ref = 'iris.provider.${_token()}';
        await store.put(_refs, ref, {'id': ref});
        await _vault.write(ref, key);
      }
      final row = <String, dynamic>{
        'id': providerId,
        'name': title,
        'baseUrl': normalized,
        'models': ids.toList(),
        'labels': names,
        'enabled': enabled,
        'editField': field,
        'timeoutSeconds': timeoutSeconds,
        'rpm': limit,
        'keyRef': ref,
      };
      await store.put(_bucket, providerId, row);
      return ProviderConfig._(row);
    } finally {
      await _collect();
    }
  });
  Future<void> remove(String id) => _write(() async {
    await store.batch([
      StoreChange.remove(_bucket, id),
      StoreChange.remove(providerDispatchBucket, id),
    ]);
    await _collect();
  });
  Future<void> setEnabled(String id, bool enabled) => _write(() async {
    final row = store.get(_bucket, id);
    if (row == null) throw const GenerationFailure('providerUnavailable');
    await store.put(_bucket, id, {...row, 'enabled': enabled});
  });
  ProviderConfig _match(String id, String endpoint, String model) {
    final p = _get(id);
    if (!p.enabled) throw const GenerationFailure('providerUnavailable');
    if (p.baseUrl != normalizeBaseUrl(endpoint)) {
      throw const GenerationFailure('endpointChanged');
    }
    if (!p.models.contains(model)) {
      throw const GenerationFailure('modelUnavailable');
    }
    return p;
  }

  Future<File> generate({
    required String providerId,
    required String expectedBaseUrl,
    required String model,
    required String prompt,
    required String size,
    required String quality,
    required List<File> references,
    required File destination,
    String? editField,
    Future<void> Function()? authorizeDispatch,
  }) async {
    forgetDownload(destination);
    _match(providerId, expectedBaseUrl, model);
    final refs = await _references(references);
    final p = _match(providerId, expectedBaseUrl, model);
    final key = await _read(p._keyRef);
    if (prompt.trim().isEmpty ||
        prompt.length > 32000 ||
        !RegExp(r'^\d{1,4}x\d{1,4}$').hasMatch(size) ||
        !const {'auto', 'low', 'medium', 'high'}.contains(quality)) {
      throw const GenerationFailure('invalidRequest');
    }
    final fields = {
      'model': model,
      'prompt': prompt,
      'size': size,
      if (quality != 'auto') 'quality': quality,
    };
    final field = _checkedField(editField ?? p.editField);
    // The studio records the dispatch only after local credentials and input
    // checks pass, but before opening an upstream connection.
    if (authorizeDispatch != null) await authorizeDispatch();
    return _Images(this).generate(p, key, fields, refs, field, destination);
  }

  final _downloads = <String, DownloadRetry>{};
  bool canRetryDownload(File destination) =>
      _downloads.containsKey(destination.absolute.path);
  void forgetDownload(File destination) =>
      _downloads.remove(destination.absolute.path);
  Future<File> retryDownload(
    DownloadRetry retry, {
    required File destination,
  }) => _Images(this).download(retry, destination);
  Future<File> retryStagedDownload({required File destination}) async {
    final retry = _downloads[destination.absolute.path];
    if (retry == null) throw const GenerationFailure('downloadUnavailable');
    return _Images(this).download(retry, destination);
  }

  /// Explicit, read-only GET /models. Never infer Images permission from it.
  Future<ProbeResult> probe({
    String? id,
    required String baseUrl,
    String apiKey = '',
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    final old = id == null ? null : _get(id);
    final key = apiKey.trim().isNotEmpty
        ? _checkedKey(apiKey)
        : await _read(_reusableRef(old, url));
    return _Images(this).probe(Uri.parse('$url/models'), key);
  }
}

// Model IDs are opaque, case-sensitive identifiers, not display names. Exclude
// whitespace, controls and bidi overrides/isolates from the selectable text.
final _unsafeModelChars = RegExp(
  r'[\s\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]',
);
String? _modelId(Object? raw) {
  if (raw is! String) return null;
  final id = raw.trim();
  return id.isEmpty || id.length > 120 || _unsafeModelChars.hasMatch(id)
      ? null
      : id;
}

String _checkedField(String field) {
  if (!RegExp(r'^[a-zA-Z0-9_.\[\]-]{1,80}$').hasMatch(field) ||
      const {'model', 'prompt', 'size', 'quality', 'n'}.contains(field)) {
    throw const GenerationFailure('editField');
  }
  return field;
}
