part of 'providers.dart';

const _imageLimit = MediaLimits.resultBytes;
const _referenceLimit = MediaLimits.referenceBytes;
const _jsonLimit = ((_imageLimit + 2) ~/ 3) * 4 + 65536;
const _urlLimit = 16384;

typedef _Reference = ({File file, int length, String type});
String? _type(List<int> b) {
  bool at(int i, List<int> magic) =>
      i + magic.length <= b.length &&
      Iterable<int>.generate(magic.length).every((j) => b[i + j] == magic[j]);
  if (at(0, [137, 80, 78, 71, 13, 10, 26, 10])) return 'png';
  if (at(0, [255, 216, 255])) return 'jpeg';
  if (at(0, 'GIF87a'.codeUnits) || at(0, 'GIF89a'.codeUnits)) return 'gif';
  if (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) return 'webp';
  if (at(4, 'ftyp'.codeUnits) && b.length >= 16) {
    final boxSize = b[0] * 16777216 + b[1] * 65536 + b[2] * 256 + b[3];
    for (var i = 8; i + 4 <= min(b.length, boxSize); i += 4) {
      if (i != 12 && (at(i, 'avif'.codeUnits) || at(i, 'avis'.codeUnits))) {
        return 'avif';
      }
    }
  }
  return null;
}

Future<List<int>> _head(File file) async {
  final f = await file.open();
  try {
    return await f.read(256);
  } finally {
    await f.close();
  }
}

Future<List<_Reference>> _references(List<File> files) async {
  if (files.length > 4) throw const GenerationFailure('reference');
  final refs = <_Reference>[];
  try {
    for (final file in List<File>.of(files)) {
      final length = await file.length();
      final type = _type(await _head(file));
      if (length < 1 ||
          length > _referenceLimit ||
          type == null ||
          type == 'avif') {
        throw const GenerationFailure('reference');
      }
      try {
        await _validatePixels(file);
      } on GenerationFailure {
        throw const GenerationFailure('reference');
      }
      refs.add((file: file, length: length, type: type));
    }
  } on FileSystemException {
    throw const GenerationFailure('reference');
  }
  return refs;
}

class _Images {
  _Images(this.service);
  final ProviderService service;

  // A fresh client has no auth/cookie state or retry interceptor. The deadline
  // closes the socket even when a peer keeps a trickle of body bytes flowing.
  Future<T> _network<T>(
    int seconds,
    Future<T> Function(HttpClient client) run, {
    required GenerationFailure Function(bool expired) failed,
  }) async {
    final duration = Duration(seconds: seconds);
    final client = HttpClient()
      ..connectionTimeout = duration
      ..findProxy = (_) => 'DIRECT';
    bool expired = false;
    final timer = Timer(duration, () {
      expired = true;
      client.close(force: true);
    });
    try {
      final result = await run(client);
      // A completed rename means the entire response arrived and was verified.
      // Local decode/flush time is not part of a network transfer deadline.
      if (expired && result is! File) throw failed(true);
      return result;
    } on GenerationFailure catch (e) {
      if (e.diagnostic != null) rethrow;
      if (expired) throw failed(true);
      rethrow;
    } catch (error) {
      throw failed(expired).withDiagnostic(
        ProviderDiagnostic(
          null,
          expired ? 'Timeout (${seconds}s)' : _transportDetail(error),
        ),
      );
    } finally {
      timer.cancel();
      client.close(force: true);
    }
  }

  void _configure(HttpClientRequest req, String accept, [String key = '']) {
    req.followRedirects = false;
    req.headers.set('Accept', accept);
    if (key.isNotEmpty) {
      req.headers.set(
        'Authorization',
        key.toLowerCase().startsWith('bearer ') ? key : 'Bearer $key',
      );
    }
  }

  int _bodyLength(HttpClientResponse r) =>
      r.compressionState == HttpClientResponseCompressionState.decompressed
      ? -1
      : r.contentLength;

  Future<Uint8List> _body(HttpClientResponse response, int limit) async {
    if (response.contentLength > limit) {
      throw const GenerationFailure('responseLimit');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > limit) {
        throw const GenerationFailure('responseLimit');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  GenerationFailure _status(int status) => switch (status) {
    401 || 403 => const GenerationFailure('upstreamAuth'),
    404 ||
    405 ||
    >= 300 && < 400 => const GenerationFailure('upstreamEndpoint'),
    429 => const GenerationFailure('upstreamRateLimit'),
    408 || 504 => const GenerationFailure('upstreamTimeout', uncertain: true),
    >= 500 => const GenerationFailure('upstreamError', uncertain: true),
    _ => const GenerationFailure('upstreamRejected'),
  };
  Future<File> generate(
    ProviderConfig p,
    String key,
    Map<String, String> fields,
    List<_Reference> refs,
    String field,
    File dest,
  ) async {
    bool sent = false, resultReceived = false;
    final result = await _network<Object>(
      p.timeoutSeconds,
      (client) async {
        final path = refs.isEmpty ? 'generations' : 'edits';
        final req = await client.postUrl(
          Uri.parse('${p.baseUrl}/images/$path'),
        );
        // The provider may have been edited while dialing or loading references.
        final live = service._match(p.id, p.baseUrl, fields['model']!);
        if (live._keyRef != p._keyRef) {
          throw const GenerationFailure('credentialChanged');
        }
        _configure(req, 'application/json, image/*', key);
        if (refs.isEmpty) {
          req.headers.contentType = ContentType.json;
          final data = utf8.encode(jsonEncode(fields));
          req.contentLength = data.length;
          sent = true;
          req.add(data);
        } else {
          final boundary = 'iris-${_token()}';
          req.headers.set(
            'Content-Type',
            'multipart/form-data; boundary=$boundary',
          );
          final prefix = utf8.encode(
            fields.entries
                .map(
                  (e) =>
                      '--$boundary\r\nContent-Disposition: form-data; name="${e.key}"\r\n\r\n${e.value}\r\n',
                )
                .join(),
          );
          final headers = [
            for (var i = 0; i < refs.length; i++)
              utf8.encode(
                '--$boundary\r\nContent-Disposition: form-data; name="$field"; filename="ref-${i + 1}.${refs[i].type}"\r\nContent-Type: image/${refs[i].type}\r\n\r\n',
              ),
          ];
          final end = utf8.encode('--$boundary--\r\n');
          req.contentLength =
              prefix.length +
              end.length +
              List.generate(
                refs.length,
                (i) => headers[i].length + refs[i].length + 2,
              ).fold<int>(0, (a, b) => a + b);
          sent = true;
          req.add(prefix);
          for (var i = 0; i < refs.length; i++) {
            req.add(headers[i]);
            await req.addStream(refs[i].file.openRead(0, refs[i].length));
            req.add([13, 10]);
          }
          req.add(end);
        }
        final response = await req.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw _status(response.statusCode)
              .withDiagnostic(await _errorResponse(response, key));
        }
        resultReceived = true;
        if (response.headers.contentType?.primaryType == 'image') {
          return _stage(response, dest, length: _bodyLength(response));
        }
        final bytes = await _body(response, _jsonLimit);
        GenerationFailure invalid(String code, {bool uncertain = false}) =>
            GenerationFailure(
              code,
              uncertain: uncertain,
              diagnostic: _preview(response.statusCode, bytes, key),
            );
        final Object? json;
        try {
          json = jsonDecode(utf8.decode(bytes));
        } on FormatException {
          throw invalid('invalidResponse');
        }
        if (json is! Map) throw invalid('invalidResponse');
        if (json['error'] != null) {
          throw invalid('upstreamError', uncertain: true);
        }
        final items = json['data'];
        if (items is! List || items.isEmpty || items.first is! Map) {
          throw invalid('noImage');
        }
        final item = items.first as Map;
        final b64 = item['b64_json'];
        if (b64 is String && b64.isNotEmpty) {
          final start =
              RegExp(r'^data:image/[a-zA-Z0-9.+-]+;base64,')
                  .matchAsPrefix(b64)
                  ?.end ??
              0;
          if (b64.length - start > ((_imageLimit + 2) ~/ 3) * 4) {
            throw const GenerationFailure('responseLimit');
          }
          try {
            final data = base64.decoder.convert(b64, start);
            return await _stage(Stream.value(data), dest, length: data.length);
          } on FormatException {
            throw const GenerationFailure('invalidImage');
          }
        }
        final url = item['url'];
        if (url is! String || url.isEmpty) {
          throw invalid('noImage');
        }
        if (url.length > _urlLimit) {
          throw const GenerationFailure('downloadUrl');
        }
        final uri = Uri.tryParse(url);
        if (uri == null ||
            !service._allowed(uri) ||
            (Uri.parse(p.baseUrl).scheme == 'https' && uri.scheme != 'https')) {
          throw const GenerationFailure('downloadUrl');
        }
        return DownloadRetry._(uri, p.timeoutSeconds);
      },
      failed: (expired) => GenerationFailure(
        resultReceived
            ? 'resultInterrupted'
            : expired
            ? 'upstreamTimeout'
            : 'network',
        uncertain: sent && !resultReceived,
      ),
    );
    if (result is File) return result;
    final retry = result as DownloadRetry;
    // Bound retained signed URLs even when the caller abandons old items.
    if (service._downloads.length >= 128) {
      service._downloads.remove(service._downloads.keys.first);
    }
    service._downloads[dest.absolute.path] = retry;
    return download(retry, dest);
  }

  Future<File> download(DownloadRetry handle, File dest) async {
    try {
      final file = await _network(handle._timeout, (client) async {
        var uri = handle._uri;
        for (var hops = 0; hops <= 4; hops++) {
          if (!service._allowed(uri)) {
            throw const GenerationFailure('downloadUrl');
          }
          final req = await client.getUrl(uri);
          _configure(req, 'image/*');
          final response = await req.close();
          if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
            final location = response.headers.value('location');
            if (location == null || location.length > _urlLimit || hops == 4) {
              throw const GenerationFailure('downloadUrl');
            }
            final Uri next;
            try {
              next = uri.resolve(location);
            } on FormatException {
              throw const GenerationFailure('downloadUrl');
            }
            if (uri.scheme == 'https' && next.scheme != 'https') {
              throw const GenerationFailure('downloadUrl');
            }
            // Do not drain an unbounded redirect body, or reuse its connection.
            await response.listen(null).cancel();
            uri = next;
            continue;
          }
          if (const {401, 403, 404, 410}.contains(response.statusCode)) {
            throw GenerationFailure(
              'downloadExpired',
              diagnostic: await _errorResponse(response),
            );
          }
          if (response.statusCode != 200) {
            throw GenerationFailure(
              'downloadFailed',
              diagnostic: await _errorResponse(response),
            );
          }
          return _stage(response, dest, length: _bodyLength(response));
        }
        throw const GenerationFailure('downloadUrl');
      }, failed: (_) => const GenerationFailure('downloadFailed'));
      service.forgetDownload(dest);
      return file;
    } on GenerationFailure catch (e) {
      if (const {'downloadUrl', 'downloadExpired'}.contains(e.code)) {
        service.forgetDownload(dest);
        throw GenerationFailure('downloadExpired', diagnostic: e.diagnostic);
      }
      throw GenerationFailure(
        e.code,
        download: handle,
        diagnostic: e.diagnostic,
      );
    }
  }

  Future<ProbeResult> probe(Uri uri, String key) async {
    try {
      return await _network(12, (client) async {
        final req = await client.getUrl(uri);
        _configure(req, 'application/json', key);
        final r = await req.close();
        if (r.statusCode == 401 || r.statusCode == 403) {
          return const ProbeResult('probeAuth');
        }
        if (r.statusCode != 200) return const ProbeResult('probeInconclusive');
        final bytes = await _body(r, 512 * 1024);
        Object? json;
        try {
          json = jsonDecode(utf8.decode(bytes));
        } on FormatException {
          return const ProbeResult('probeInconclusive');
        }
        if (json is! Map || json['error'] != null || json['success'] == false) {
          return const ProbeResult('probeInconclusive');
        }
        final rows = json['data'];
        if (rows is! List) return const ProbeResult('probeInconclusive');
        // Preserve gateway order and keep usable rows in mixed catalogs. Only
        // saving a selection has a 30-model cap; names do not prove capability.
        final ids = <String>{};
        final token = key.toLowerCase().startsWith('bearer ')
            ? key.substring(7).trim()
            : key;
        for (final item in rows) {
          final id = item is Map ? _modelId(item['id']) : null;
          if (id != null && (token.isEmpty || !id.contains(token))) ids.add(id);
        }
        if (rows.isNotEmpty && ids.isEmpty) {
          return const ProbeResult('probeInconclusive');
        }
        return ProbeResult('probeListed', listedModels: List.unmodifiable(ids));
      }, failed: (_) => const GenerationFailure('probeOffline'));
    } on GenerationFailure catch (e) {
      return ProbeResult(
        e.code == 'responseLimit' ? 'probeInconclusive' : e.code,
      );
    }
  }
}

/// Keep the previous destination untouched until the original has decoded.
Future<File> _stage(
  Stream<List<int>> source,
  File dest, {
  required int length,
}) async {
  if (length > _imageLimit) throw const GenerationFailure('responseLimit');
  final tmp = File('${dest.path}.${_token()}.part');
  try {
    await dest.parent.create(recursive: true);
    final file = await tmp.open(mode: FileMode.write);
    int total = 0;
    try {
      await for (final chunk in source) {
        total += chunk.length;
        if (total > _imageLimit) throw const GenerationFailure('responseLimit');
        await file.writeFrom(chunk);
      }
      await file.flush();
    } finally {
      await file.close();
    }
    if (total == 0 ||
        (length >= 0 && length != total) ||
        _type(await _head(tmp)) == null) {
      throw const GenerationFailure('invalidImage');
    }
    await _validatePixels(tmp);
    return await tmp.rename(dest.path);
  } on FileSystemException {
    throw const GenerationFailure('saveFailed');
  } finally {
    try {
      if (await tmp.exists()) await tmp.delete();
    } on FileSystemException {
      /* Best-effort staging cleanup. */
    }
  }
}

Future<void> _decoderTail = Future.value();
Future<void> _validatePixels(File file) {
  // Native decoders may allocate at original size even for a tiny target.
  final next = _decoderTail.then((_) => _decode(file));
  _decoderTail = next.then<void>((_) {}, onError: (Object _) {});
  return next;
}

Future<void> _decode(File file) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (!MediaLimits.acceptsDimensions(descriptor.width, descriptor.height)) {
      throw const GenerationFailure('imageDimensions');
    }
    codec = await descriptor.instantiateCodec(targetWidth: 1, targetHeight: 1);
    final frame = await codec.getNextFrame();
    frame.image.dispose();
  } on GenerationFailure {
    rethrow;
  } catch (_) {
    throw const GenerationFailure('invalidImage');
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
