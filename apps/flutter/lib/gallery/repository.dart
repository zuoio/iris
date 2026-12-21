import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../core/store.dart';
import '../library/library.dart';
import 'catalog.dart';

class GalleryRepository {
  GalleryRepository(
    this.media, {
    this.loadCatalog = GalleryCatalog.load,
    this.allowLoopbackHttp = false,
  });
  final MediaLibrary media;
  final Future<GalleryCatalog> Function() loadCatalog;
  final bool allowLoopbackHttp;
  IrisStore get store => media.store;
  Future<GalleryCatalog>? _loading;
  Future<GalleryCatalog> catalog() =>
      _loading ??= loadCatalog().catchError((Object e) {
        _loading = null;
        throw e;
      });

  List<GalleryItem> get uploads {
    final rows = store.all('materials')
      ..sort((a, b) => (b['createdAt'] as int).compareTo(a['createdAt']));
    return rows.map(GalleryItem.new).toList();
  }

  // Selection identifies an exact variant, favorites cover the whole group.
  Map<MaterialKind, GalleryItem> selection(GalleryCatalog? index) {
    final local = {for (final item in uploads) item.id: item};
    final result = <MaterialKind, GalleryItem>{};
    for (final kind in MaterialKind.values) {
      final id = store.get('gallerySelection', kind.name)?['item'];
      final item = local[id] ?? index?.byId[id];
      if (item != null && item.kind == kind) result[kind] = item;
    }
    return result;
  }

  Set<String> get favorites => {
    for (final row in store.all('galleryFavorites')) row['id'] as String,
  };

  // Store batches are serialized. A reopened page must see the last tap even
  // if the previous route was popped while its write was still in flight.
  Future<void>? _saving;
  Future<void> get saved => _saving ?? Future.value();
  Future<void> _save(Future<void> operation) {
    final pending = operation.then<void>((_) {}, onError: (Object _) {});
    _saving = pending;
    pending.then((_) {
      if (_saving == pending) _saving = null;
    });
    return operation;
  }

  Future<void> remember(MaterialKind kind, GalleryItem? item) => _save(
    item == null
        ? store.remove('gallerySelection', kind.name)
        : store.put('gallerySelection', kind.name, {'item': item.id}),
  );

  Future<void> favorite(GalleryItem item, bool active) => _save(
    active
        ? store.put('galleryFavorites', item.favoriteKey, {})
        : store.remove('galleryFavorites', item.favoriteKey),
  );

  StoreChange upload(RecordMap ticket, RecordMap ref, String filename) {
    final name = (ticket['name'] as String).trim();
    final fallback = filename
        .replaceFirst(RegExp(r'\.[^.]+$'), '')
        .characters
        .take(60)
        .toString();
    return StoreChange.put('materials', ref['id'], {
      'category': ticket['category'],
      'source': 'local',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'name': name.isNotEmpty
          ? name
          : fallback.isEmpty
          ? 'Iris'
          : fallback,
      'description': ticket['description'],
      'reference': ref,
    });
  }

  Future<void> edit(String id, String name, String description) async {
    final row = store.get('materials', id);
    if (row == null ||
        name.trim().isEmpty ||
        name.length > 60 ||
        description.length > 600) {
      throw const FormatException();
    }
    await store.put('materials', id, {
      ...row,
      'name': name.trim(),
      'description': description.trim(),
    });
  }

  Future<void> remove(String id) async {
    await saved;
    final row = store.get('materials', id);
    if (row == null) return;
    final item = GalleryItem(row);
    await _save(
      store.batch([
        StoreChange.remove('materials', id),
        StoreChange.remove('galleryFavorites', item.favoriteKey),
        if (store.get('gallerySelection', item.kind.name)?['item'] == id)
          StoreChange.remove('gallerySelection', item.kind.name),
      ]),
    );
    await media.collectOrphans();
  }

  // Only the bundled index can supply a network address. Never reuse provider clients.
  Future<RecordMap> acquire(String id) async {
    final entry = (await catalog()).byId[id];
    if (entry == null) throw const FormatException();
    final size = entry.data['size'] as int, hash = entry.data['hash'] as String;
    if (size <= 0 || size > MediaLibrary.referenceLimit) {
      throw const FormatException();
    }
    Future<bool> matches(File file) async =>
        await file.length() == size &&
        (await sha256.bind(file.openRead()).first).toString() == hash;
    final cached = await media.cachedReference(hash);
    if (cached != null) {
      var valid = false;
      try {
        valid = await matches(media.resolve(cached['path']));
        if (valid) return cached;
      } finally {
        if (!valid) media.releaseReference(cached['path']);
      }
    }
    final uri = Uri.parse(entry.data['originalUrl']);
    if (uri.userInfo.isNotEmpty ||
        (uri.scheme != 'https' &&
            !(allowLoopbackHttp &&
                !kReleaseMode &&
                uri.scheme == 'http' &&
                uri.host == '127.0.0.1'))) {
      throw const FormatException();
    }
    final file = await media.staging(newId());
    const timeout = Duration(seconds: 30);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.followRedirects = false;
      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200 ||
          (response.contentLength >= 0 && response.contentLength != size)) {
        throw const FormatException();
      }
      final writer = await file.open(mode: FileMode.write);
      try {
        var received = 0;
        await for (final bytes in response.timeout(timeout)) {
          received += bytes.length;
          if (received > size) throw const FormatException();
          await writer.writeFrom(bytes);
        }
      } finally {
        await writer.close();
      }
      if (!await matches(file)) throw const FormatException();
      final ref = await media.importReference(file);
      try {
        await store.put('galleryCache', hash, {'reference': ref});
        return ref;
      } catch (_) {
        media.releaseReference(ref['path']);
        rethrow;
      }
    } finally {
      client.close(force: true);
      if (await file.exists()) await file.delete();
    }
  }
}
