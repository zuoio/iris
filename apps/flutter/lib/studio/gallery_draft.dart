part of 'controller.dart';

extension StudioGallery on StudioController {
  // Share the Android lost-data ticket, but never attach a gallery upload to a composer.
  Future<String> beginGalleryPicker(
    MaterialKind kind,
    String name,
    String description,
  ) => _atomic(() async {
    if (pendingPickerToken != null) throw const StudioError('busy');
    if (name.length > 60 || description.length > 600) {
      throw const FormatException();
    }
    final token = newId();
    await store.put('studio', StudioController._pickerOwner, {
      'token': token,
      'category': kind.name,
      'name': name.trim(),
      'description': description.trim(),
    });
    return token;
  });

  bool get hasPendingGallery => references.any((r) => r['galleryId'] != null);
  bool preparing(String id) => _preparing.contains(id);
  bool get hasNewDraft => store.get('drafts', _fresh) != null;

  Future<void> startGallery(
    Map<MaterialKind, GalleryItem> selected,
    String body,
    CreativeEntry? style, {
    bool replace = false,
  }) async {
    final items = Map.of(selected);
    final pending = <StudioRow>[];
    await _atomic(() async {
      if (items.isEmpty || (hasNewDraft && !replace)) {
        throw const StudioError('protectedDraft');
      }
      final refs = <StudioRow>[];
      for (final kind in MaterialKind.values) {
        final item = items[kind];
        if (item == null) continue;
        if (item.kind != kind) throw const StudioError('draftChanged');
        if (item.local) {
          final ref =
              store.get('materials', item.id)?['reference'] as StudioRow?;
          if (ref == null) throw const StudioError('missingFile');
          await _validateRef(ref);
          refs.add(ref);
        } else {
          final slot = {'id': newId(), 'galleryId': item.id};
          pending.add(slot);
          refs.add(slot);
        }
      }
      final owner = _newComposerId();
      final previous = store.get('drafts', _fresh);
      if (previous != null && previous['owner'] != owner) {
        throw const StudioError('protectedDraft');
      }
      await store.put('drafts', _fresh, {
        'owner': owner,
        'settings': previous?['settings'] ?? settings,
        'prompt': galleryPrompt(body, items, style),
        'references': refs,
      });
      activeId = owner;
      editorVersion++;
      _changed();
    });
    for (final ref in pending) {
      unawaited(prepareGallery(ref));
    }
    if (replace) unawaited(_collectReleased());
  }

  // A pending slot is durable; in-flight state is not. Interrupted GETs become
  // individually retryable on restart, never a generation or a draft overwrite.
  Future<void> prepareGallery(StudioRow ref) async {
    final token = ref['id'] as String;
    final owner = activeId;
    if (!references.any(
          (row) => row['id'] == token && row['galleryId'] != null,
        ) ||
        !_preparing.add(token)) {
      return;
    }
    _changed();
    StudioRow? acquired;
    try {
      final ready = await gallery.acquire(ref['galleryId']);
      acquired = ready;
      if (_disposed) return;
      await _atomic(() async {
        final row = store.get('drafts', _fresh);
        if (row == null || row['owner'] != owner) return;
        final refs = studioRefs(row);
        final i = refs.indexWhere(
          (r) => r['id'] == token && r['galleryId'] == ref['galleryId'],
        );
        if (i < 0) return;
        refs[i] = {...ready, 'gallerySlot': token};
        await store.put('drafts', _fresh, {...row, 'references': refs});
      });
    } catch (_) {
      if (!_disposed &&
          activeId == owner &&
          references.any((r) => r['id'] == token)) {
        notice = 'preparing';
      }
    } finally {
      if (acquired != null) library.releaseReference(acquired['path']);
      _preparing.remove(token);
      _changed();
    }
  }
}
