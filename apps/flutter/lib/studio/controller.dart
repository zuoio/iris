import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/store.dart';
import '../gallery/catalog.dart';
import '../gallery/creative.dart';
import '../gallery/repository.dart';
import '../library/library.dart';
import '../providers/providers.dart';
import 'dimensions.dart';

part 'coordinator.dart';
part 'gallery_draft.dart';
part 'messages.dart';

typedef StudioRow = Map<String, dynamic>;
typedef GenerationQueueItem = ({
  String id,
  String status,
  String prompt,
  String providerName,
  String model,
  int position,
  int count,
});
List<StudioRow> studioRefs(StudioRow row) => [
  for (final ref in (row['references'] as List? ?? const []))
    Map<String, dynamic>.from(ref as Map),
];

class StudioError implements MediaException {
  const StudioError(this.code);
  final String code;
  @override
  String get zh => studioErrorText(code)?.$1 ?? '操作未完成。';
  @override
  String get en => studioErrorText(code)?.$2 ?? 'Action not completed.';
}

const _defaults = <String, dynamic>{
  'ratio': '1:1',
  'resolution': '1k',
  'quality': 'auto',
  'count': 1,
};
const _fresh = 'new';
const _busyStates = {'queued', 'sending', 'saving', 'downloading'};
int _now() => DateTime.now().millisecondsSinceEpoch;

class StudioController extends ChangeNotifier {
  StudioController(
    this.store,
    this.providers,
    this.library, {
    GalleryRepository? gallery,
    this.protectGeneration,
    this.dispatchNow = _now,
  }) : gallery = gallery ?? GalleryRepository(library) {
    activeId = _newComposerId();
    store.addListener(_storeChanged);
  }
  final Future<void> Function(bool active)? protectGeneration;
  final int Function() dispatchNow;
  final _claiming = <String>{};
  Timer? _rateTimer;

  void _storeChanged() {
    _changed();
    if (_rateTimer != null) _pump();
  }

  Future<void>? _backgroundStart;
  int _backgroundPreparations = 0;
  final IrisStore store;
  final ProviderService providers;
  final MediaLibrary library;
  final GalleryRepository gallery;
  final _preparing = <String>{};
  final _queues = <String, Queue<String>>{};
  int _localWorkers = 0;
  final Set<String> _workers = {};
  final Set<String> _localLocks = {};
  final _localPermits = <String, Completer<void>>{};
  final Map<String, String> _writeFailures = {};
  final _diagnostics = <String, ProviderDiagnostic>{};
  ProviderDiagnostic? diagnosticFor(String id) => _diagnostics[id];
  Future<void> _tail = Future.value();
  Future<void>? _initialization;
  bool _disposed = false;
  late String activeId;
  int editorVersion = 0;
  bool checkedPicker = false;
  List<StudioRow> get recoveredAttachments =>
      studioRefs(store.get('drafts', 'picker') ?? {});
  Future<void> _withImports(
    List<File> files,
    Future<void> Function(List<StudioRow> refs) attach,
  ) async {
    final refs = <StudioRow>[];
    try {
      for (final f in files) {
        final ref = await library.importReference(f);
        refs.add(ref);
        await _validateRef(ref);
      }
      await attach(refs);
    } finally {
      for (final ref in refs) {
        library.releaseReference(ref['path']);
      }
      await _collectReleased();
    }
  }

  static const _pickerOwner = 'pickerOwner';
  String? get pendingPickerToken =>
      store.get('studio', _pickerOwner)?['token'] as String?;
  StudioRow _withoutPicker(StudioRow row) => {...row}..remove('pickerToken');

  // A token on the draft (not just the session ID) witnesses that exact composer.
  // Edits drop it, even when the user later changes the text back to its old value.
  Future<String> beginPicker() {
    final owner = activeId;
    return _atomic(() async {
      _editable(owner);
      if (references.length >= 4) throw const StudioError('refLimit');
      final slot = _slot(owner), token = newId();
      await store.batch([
        ..._retirePicker(store.get('studio', _pickerOwner)),
        StoreChange.put('drafts', slot, {
          'settings': settings,
          ...draft,
          'owner': owner,
          'pickerToken': token,
        }),
        StoreChange.put('studio', _pickerOwner, {
          'slot': slot,
          'owner': owner,
          'token': token,
        }),
      ]);
      return token;
    });
  }

  List<StoreChange> _retirePicker(StudioRow? ticket) {
    if (ticket == null) return [];
    if (ticket['category'] != null) {
      return [const StoreChange.remove('studio', _pickerOwner)];
    }
    final slot = ticket['slot'] as String, row = store.get('drafts', slot);
    return [
      StoreChange.remove('studio', _pickerOwner),
      if (row != null &&
          row['owner'] == ticket['owner'] &&
          row['pickerToken'] == ticket['token'])
        if ((row['prompt'] as String? ?? '').isEmpty && studioRefs(row).isEmpty)
          StoreChange.remove('drafts', slot)
        else
          StoreChange.put('drafts', slot, _withoutPicker(row)),
    ];
  }

  Future<void> cancelPicker(String? token) => _atomic(() async {
    final ticket = store.get('studio', _pickerOwner);
    if (token != null && ticket?['token'] == token) {
      await store.batch(_retirePicker(ticket));
    }
  });

  /// The same reconciliation handles normal picker returns and Android lost data.
  /// A stale result can append to the recovery tray, but cannot edit another draft.
  Future<void> finishPicker(String? token, List<File> files) async {
    if (files.isEmpty) {
      await cancelPicker(token);
      return;
    }
    try {
      if (files.length > 4) throw const StudioError('refLimit');
      await _withImports(
        files,
        (refs) => _atomic(() async {
          final ticket = store.get('studio', _pickerOwner);
          final mine = token != null && token == ticket?['token']
              ? ticket
              : null;
          if (mine != null && mine['category'] != null && refs.length == 1) {
            await store.batch([
              ..._retirePicker(mine),
              gallery.upload(
                mine,
                refs.single,
                files.single.uri.pathSegments.last,
              ),
            ]);
            return;
          }
          final owner = mine?['owner'] as String?,
              slot = mine?['slot'] as String?;
          final row = slot == null ? null : store.get('drafts', slot);
          final attach =
              owner != null &&
              slot != null &&
              row != null &&
              row['owner'] == owner &&
              row['pickerToken'] == token &&
              _slot(owner) == slot &&
              !busy(owner) &&
              studioRefs(row).length + refs.length <= 4;
          await store.batch([
            ..._retirePicker(mine),
            if (attach)
              StoreChange.put('drafts', slot, {
                ..._withoutPicker(row),
                'references': [...studioRefs(row), ...refs],
              })
            else
              StoreChange.put('drafts', 'picker', {
                'references': [...recoveredAttachments, ...refs],
              }),
          ]);
        }),
      );
    } catch (_) {
      await cancelPicker(token);
      rethrow;
    }
  }

  Future<void> acceptPickerResult() =>
      _appendRefs(activeId, [], fromPicker: true);
  Future<void> discardPickerResult() => _atomic(() async {
    await store.remove('drafts', 'picker');
    await _collectReleased();
  });
  Future<void> _collectReleased() async {
    try {
      await library.collectOrphans();
    } catch (_) {
      notice = 'cleanup';
      _changed();
    }
  }

  String? notice;
  void _changed() {
    if (_disposed) return;
    if (notice == 'preparing' &&
        !references.any(
          (row) => row['galleryId'] != null && !_preparing.contains(row['id']),
        )) {
      notice = null;
    }
    notifyListeners();
  }

  void clearNotice() {
    notice = null;
    _changed();
  }

  // Serialize check-and-write operations, never a network call. In particular,
  // a second tap must observe the committed state from the first tap.
  Future<T> _atomic<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> initialize() => _initialization ??= _recover();
  String _slot(String id) => store.get('sessions', id) == null ? _fresh : id;
  // Reopen the composer, not a copy: a pending picker still witnesses this owner.
  // An ambiguous legacy row stays protected until explicitly restored or discarded.
  String _newComposerId() {
    final owner = store.get('drafts', _fresh)?['owner'];
    if (owner is String &&
        owner.trim().isNotEmpty &&
        owner != _fresh &&
        owner != 'picker' &&
        store.get('sessions', owner) == null) {
      return owner;
    }
    return newId();
  }

  StudioRow? _ownedDraft(String id) {
    final row = store.get('drafts', _slot(id));
    return row?['owner'] == id ? row : null;
  }

  bool get hasRecovery =>
      _slot(activeId) == _fresh &&
      store.get('drafts', _fresh) != null &&
      _ownedDraft(activeId) == null;
  StudioRow get draft => _ownedDraft(activeId) ?? {};
  String get prompt => draft['prompt'] as String? ?? '';
  List<StudioRow> get references => studioRefs(draft);
  List<StudioRow> get history => store.all('sessions').toList()
    ..sort((a, b) => (b['updatedAt'] as int).compareTo(a['updatedAt'] as int));
  List<StudioRow> get batches =>
      store.all('batches').where((r) => r['sessionId'] == activeId).toList()
        ..sort(
          (a, b) => (a['sequence'] as int).compareTo(b['sequence'] as int),
        );
  List<StudioRow> items(String batchId) =>
      store.all('items').where((r) => r['batchId'] == batchId).toList()
        ..sort((a, b) => (a['index'] as int).compareTo(b['index'] as int));
  String status(StudioRow item) =>
      _writeFailures[item['id']] ?? item['status'] as String;
  String visibleStatus(StudioRow item) =>
      _localPermits.containsKey(item['id']) ? 'queued' : status(item);
  List<GenerationQueueItem> get generationQueue {
    final waiting = _queues.values
        .expand((queue) => queue)
        .followedBy(_localPermits.keys);
    final order = {for (final (i, id) in waiting.indexed) id: i};
    final rows =
        store
            .all('items')
            .where((r) => _busyStates.contains(visibleStatus(r)))
            .toList()
          ..sort((a, b) {
            final aIndex = order[a['id']], bIndex = order[b['id']];
            if (aIndex != null && bIndex != null) {
              return aIndex.compareTo(bIndex);
            }
            if (aIndex != null) return 1;
            if (bIndex != null) return -1;
            return (a['startedAt'] as int? ?? 0).compareTo(
              b['startedAt'] as int? ?? 0,
            );
          });
    final entries = <GenerationQueueItem>[];
    for (final row in rows) {
      final batch = store.get('batches', row['batchId']);
      if (batch == null) continue;
      entries.add((
        id: row['id'] as String,
        status: visibleStatus(row),
        prompt: batch['prompt'] as String? ?? '',
        providerName: batch['providerName'] as String? ?? '',
        model: batch['model'] as String? ?? '',
        position: (row['index'] as int? ?? 0) + 1,
        count: batch['count'] as int? ?? 1,
      ));
    }
    return entries;
  }

  bool busy(String id) => store
      .all('items')
      .any(
        (r) =>
            r['sessionId'] == id &&
            (_busyStates.contains(status(r)) || _localLocks.contains(r['id'])),
      );
  StudioRow get settings {
    final result = {
      ..._defaults,
      ...?store.get('studio', 'settings'),
      ...?(draft['settings'] as Map?)?.cast<String, dynamic>(),
    };
    final choices = providers.entries.where(
      (p) => p.enabled && p.models.isNotEmpty,
    );
    if (!choices.any(
      (p) => p.id == result['providerId'] && p.models.contains(result['model']),
    )) {
      result['providerId'] = choices.firstOrNull?.id;
      result['model'] = choices.firstOrNull?.models.first;
    }
    return {
      for (final key in [..._defaults.keys, 'providerId', 'model'])
        key: result[key],
    };
  }

  void _editable(String target) {
    if (activeId != target) throw const StudioError('draftChanged');
    if (hasRecovery) throw const StudioError('protectedDraft');
  }

  Future<void> _updateDraft(
    String target,
    StudioRow patch, {
    bool refreshText = false,
    bool preferences = false,
    StudioRow Function()? resolvePatch,
  }) => _atomic(() async {
    _editable(target);
    patch = resolvePatch?.call() ?? patch;
    final releasing = patch.containsKey('references') && references.isNotEmpty;
    final next = {
      ..._withoutPicker(draft),
      'id': _slot(target),
      'owner': target,
      'settings': settings,
      ...patch,
    };
    final options = (next['settings'] as Map).cast<String, dynamic>();
    if (!studioRatios.contains(options['ratio']) ||
        !studioResolutions.contains(options['resolution']) ||
        !studioQualities.contains(options['quality']) ||
        ![1, 2, 3, 4].contains(options['count'])) {
      throw const StudioError('settings');
    }
    await store.batch([
      if (preferences) StoreChange.put('studio', 'settings', options),
      if ((next['prompt'] as String? ?? '').isNotEmpty ||
          studioRefs(next).isNotEmpty)
        StoreChange.put('drafts', _slot(target), next)
      else
        StoreChange.remove('drafts', _slot(target)),
    ]);
    if (releasing) await _collectReleased();
    if (refreshText) editorVersion++;
    _changed();
  });
  Future<void> setPrompt(String text, {bool refreshText = false}) =>
      _updateDraft(activeId, {'prompt': text}, refreshText: refreshText);
  Future<void> setSettings(StudioRow patch) => _updateDraft(
    activeId,
    {},
    resolvePatch: () => {
      'settings': {...settings, ...patch},
    },
    preferences: true,
  );
  Future<void> resetFrom(StudioRow batch) => _updateDraft(activeId, {
    'prompt': batch['prompt'],
    'references': studioRefs(batch),
  }, refreshText: true);
  Future<void> restoreDraft() => _atomic(() async {
    if (!hasRecovery) return;
    await store.put('drafts', _fresh, {
      ..._withoutPicker(store.get('drafts', _fresh)!),
      'owner': activeId,
    });
    editorVersion++;
    _changed();
  });
  Future<void> discardDraft() {
    final target = activeId;
    return _atomic(() async {
      if (target != activeId) throw const StudioError('draftChanged');
      await store.remove('drafts', _slot(target));
      await _collectReleased();
      editorVersion++;
      _changed();
    });
  }

  Future<void> openSession(String? id) => _atomic(() async {
    if (id != null && store.get('sessions', id) == null) return;
    activeId = id ?? _newComposerId();
    editorVersion++;
    _changed();
  });
  Future<void> rename(String id, String name) => _atomic(() async {
    final row = store.get('sessions', id);
    final title = name.trim();
    if (title.isEmpty) {
      throw const StudioError('title');
    }
    if (row != null) await store.put('sessions', id, {...row, 'title': title});
  });
  Future<void> _validateRef(StudioRow ref) async {
    if (!{
      'image/png',
      'image/jpeg',
      'image/webp',
      'image/gif',
    }.contains(ref['mime'])) {
      throw const StudioError('format');
    }
    final path = ref['path'];
    if (path is! String) throw const StudioError('missingFile');
    final f = library.resolve(path);
    if (!await f.exists()) throw const StudioError('missingFile');
    final length = await f.length();
    if (length > MediaLibrary.referenceLimit || length == 0) {
      throw const StudioError('fileSize');
    }
  }

  Future<void> useReference(Map<String, dynamic> ref) async {
    try {
      await _appendRefs(activeId, [ref]);
    } finally {
      if (ref['path'] is String) library.releaseReference(ref['path']);
    }
  }

  Future<void> _appendRefs(
    String target,
    List<StudioRow> incoming, {
    bool fromPicker = false,
  }) => _atomic(() async {
    _editable(target);
    if (fromPicker) {
      incoming = recoveredAttachments.take(4 - references.length).toList();
      if (incoming.isEmpty) return;
    }
    final refs = [...references, ...incoming];
    if (refs.length > 4) throw const StudioError('refLimit');
    for (final ref in incoming) {
      await _validateRef(ref);
    }
    // Keep only media fields, not a whole artwork and its recursive reference tree.
    final slim = [
      for (final ref in refs)
        {
          for (final key in [
            'id',
            'path',
            'width',
            'height',
            'mime',
            'mediaId',
            'galleryId',
          ])
            if (ref.containsKey(key)) key: ref[key],
        },
    ];
    final remaining = recoveredAttachments.skip(incoming.length).toList();
    await store.batch([
      StoreChange.put('drafts', _slot(target), {
        ..._withoutPicker(draft),
        'id': _slot(target),
        'owner': target,
        'settings': settings,
        'references': slim,
      }),
      if (fromPicker)
        if (remaining.isEmpty)
          StoreChange.remove('drafts', 'picker')
        else
          StoreChange.put('drafts', 'picker', {'references': remaining}),
    ]);
  });
  Future<void> moveRef(int from, int to) {
    final owner = activeId;
    final before = references;
    if (from == to ||
        from < 0 ||
        to < 0 ||
        from >= before.length ||
        to >= before.length) {
      return Future.value();
    }
    return _atomic(() async {
      _editable(owner);
      final row = draft;
      final current = studioRefs(row);
      // A pending gallery slot may have finished downloading during the drag.
      // Move the latest rows, never resurrect a removed or replaced reference.
      if (current.length != before.length ||
          current.indexed.any(
            (entry) => !_sameRef(before[entry.$1], entry.$2),
          )) {
        throw const StudioError('draftChanged');
      }
      current.insert(to, current.removeAt(from));
      await store.put('drafts', _slot(owner), {...row, 'references': current});
    });
  }

  bool _sameRef(StudioRow ref, StudioRow row) =>
      (ref['galleryId'] != null && row['gallerySlot'] == ref['id']) ||
      (row['id'] == ref['id'] && row['path'] == ref['path']);

  Future<void> removeRef(int index) {
    final original = references;
    if (index < 0 || index >= original.length) return Future.value();
    final ref = original[index];
    bool same(StudioRow row) => _sameRef(ref, row);
    // A second tap can arrive before the first transaction updates the chips.
    return _updateDraft(
      activeId,
      {},
      resolvePatch: () {
        final current = references;
        final at = index < current.length && same(current[index])
            ? index
            : current.indexWhere(same);
        if (at >= 0) current.removeAt(at);
        return {'references': current};
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _rateTimer?.cancel();
    _releaseBackgroundIfIdle();
    for (final permit in _localPermits.values) {
      permit.completeError(const StudioError('busy'));
    }
    _localPermits.clear();
    store.removeListener(_storeChanged);
    super.dispose();
  }
}
