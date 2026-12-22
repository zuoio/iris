import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart'
    show SliverConstraints, SliverGridGeometry, SliverGridLayout;

import '../core/identity.dart';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/lang.dart';
import '../core/media_limits.dart';
import '../core/store.dart';

part 'media_files.dart';
part 'library_page.dart';
part 'browse_controls.dart';
part 'selection_controls.dart';
part 'artwork_preview.dart';

typedef MediaRecord = Map<String, dynamic>;
typedef UseReference = Future<void> Function(Map<String, dynamic> reference);

class MediaException implements Exception {
  const MediaException(this.zh, this.en);
  final String zh, en;
  @override
  String toString() => '$zh / $en';
}

/// One instance per private media directory. Recover before producers start.
class MediaLibrary {
  MediaLibrary(this.store, this.root);
  final IrisStore store;
  final Directory root;
  UseReference? onUseReference;

  static const referenceLimit = MediaLimits.referenceBytes;
  static const resultLimit = MediaLimits.resultBytes;
  static const _resultExtensions = ['png', 'jpg', 'gif', 'webp', 'avif'];
  static const _channel = MethodChannel('iris/media');
  static const _dirs = {'images', 'references', 'cache', 'staging'};
  static final _idPattern = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
  final _pins = <String, int>{};
  final _deferred = <String>{};

  /// Intents still on disk after an unsuccessful local recovery. No request is sent.
  Set<String> get deferredWrites => Set.unmodifiable(_deferred);
  bool cleanupPending = false;
  Future<void> _tail = Future.value();

  // Serialize publication, thumbnail generation and reclamation. A failed job
  // must not poison the queue for subsequent items.
  Future<T> _exclusive<T>(Future<T> Function() op) {
    final next = _tail.then((_) => op());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  void _checkId(String id) {
    if (!_idPattern.hasMatch(id)) throw ArgumentError('Invalid media ID');
  }

  File resolve(String relative) {
    final parts = relative.split('/');
    if (parts.length != 2 ||
        !_dirs.contains(parts.first) ||
        !RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,190}$').hasMatch(parts.last) ||
        parts.last.endsWith('.')) {
      throw ArgumentError('Invalid private media path');
    }
    final dir = Directory('${root.absolute.path}/${parts.first}');
    final f = File('${dir.path}/${parts.last}');
    for (final p in [dir.path, f.path]) {
      if (FileSystemEntity.typeSync(p, followLinks: false) ==
          FileSystemEntityType.link) {
        throw ArgumentError('Linked media paths are not supported');
      }
    }
    return f;
  }

  Future<File> _location(String relative) async {
    final file = resolve(relative);
    await file.parent.create(recursive: true);
    return file;
  }

  /// A stable destination, not an allocated file. The producer publishes a
  /// complete, bounded response here by rename. Never truncate on lookup.
  Future<File> staging(String itemId) {
    _checkId(itemId);
    return _location('staging/$itemId.part');
  }

  Future<MediaRecord> saveResult(
    String itemId,
    File staged,
    MediaRecord metadata,
  ) => _exclusive(() async {
    _checkId(itemId);
    final existing = store.get('images', itemId);
    if (existing != null) return existing;
    final journal = store.get('mediaWrites', itemId);
    if (journal != null &&
        !_deferred.contains(itemId) &&
        _validIntent(journal)) {
      try {
        return await _finish(journal, verify: true);
      } on FormatException {
        _deferred.add(itemId);
      } on MediaValidationException {
        // A user-authorized fresh result can repair a damaged local intent;
        // don't let an old corrupt file force the same failure forever.
        _deferred.add(itemId);
      }
    }
    // Repair a quarantined intent from the coordinator's persisted snapshot.
    // A valid renamed file is still locally salvageable without a POST.
    if (journal != null && !await staged.exists()) {
      final candidates = <File>[];
      for (final ext in _resultExtensions) {
        final f = resolve('images/$itemId.$ext');
        if (await f.exists()) candidates.add(f);
      }
      if (candidates.isEmpty) throw _missingResult;
      if (candidates.length == 1) staged = candidates.single;
    }
    final file = await staging(itemId);
    if (staged.absolute.path != file.absolute.path) {
      await _copyBounded(staged, file, resultLimit);
    }
    final info = await _inspect(file, resultLimit);
    final refs = metadata['references'];
    final row = <String, dynamic>{
      'id': itemId,
      'path': 'images/$itemId.${info.ext}',
      ...info.fields,
      for (final key in [
        'prompt',
        'providerId',
        'providerName',
        'model',
        'size',
        'ratio',
        'resolution',
        'quality',
      ])
        key: metadata[key] is String ? metadata[key] : '',
      'createdAt': metadata['createdAt'] is int
          ? metadata['createdAt']
          : DateTime.now().millisecondsSinceEpoch,
      'favorite': false,
      'references': [
        if (refs is List)
          for (final ref in refs.whereType<Map>()) _referenceFields(ref),
      ],
    };
    // Persist the intent before rename; the original or the stage will exist
    // on either side of a crash, never require a second supplier request.
    await store.put('mediaWrites', itemId, row);
    return _finish(row);
  });

  bool _validIntent(MediaRecord row) {
    final id = row['id'];
    return id is String &&
        _idPattern.hasMatch(id) &&
        _resultExtensions.any((ext) => row['path'] == 'images/$id.$ext') &&
        row['width'] is int &&
        row['height'] is int &&
        row['mime'] is String &&
        row['references'] is List &&
        row['favorite'] is bool &&
        row['createdAt'] is int &&
        (row['createdAt'] as int).abs() <= 8640000000000000 &&
        [
          'prompt',
          'model',
          'providerId',
          'providerName',
          'size',
          'ratio',
          'resolution',
          'quality',
        ].every((key) => row[key] is String);
  }

  Future<MediaRecord> _finish(MediaRecord row, {bool verify = false}) async {
    if (!_validIntent(row)) {
      throw const FormatException('Invalid media journal');
    }
    final id = row['id'] as String, path = row['path'] as String;
    final output = await _location(path);
    final stage = await staging(id);
    final renamed = await output.exists();
    if (verify) {
      if (!renamed && !await stage.exists()) throw _missingResult;
      final info = await _inspect(renamed ? output : stage, resultLimit);
      if (path != 'images/$id.${info.ext}' ||
          info.width != row['width'] ||
          info.height != row['height'] ||
          info.fields['mime'] != row['mime']) {
        throw const FormatException('Media journal does not match file');
      }
    }
    if (!verify || !renamed) await stage.rename(output.path);
    await store.batch([
      StoreChange.put('images', id, row),
      StoreChange.remove('mediaWrites', id),
    ]);
    _deferred.remove(id);
    return row;
  }

  MediaRecord _referenceFields(Map ref) {
    final path = ref['path'];
    if (path is! String ||
        !(path.startsWith('images/') || path.startsWith('references/'))) {
      throw const MediaException(
        '参考图位置无效，请重新选择。',
        'Invalid reference. Pick the image again.',
      );
    }
    resolve(path);
    return {
      for (final k in ['id', 'path', 'width', 'height', 'mime', 'name'])
        if (ref[k] is String || ref[k] is int) k: ref[k],
    };
  }

  Future<MediaRecord> importReference(File file) => _exclusive(() async {
    final id = newId();
    final tmp = await _location('references/$id.tmp');
    try {
      await _copyBounded(file, tmp, referenceLimit);
      final info = await _inspect(tmp, referenceLimit, reference: true);
      final path = 'references/$id.${info.ext}';
      await tmp.rename(resolve(path).path);
      _pins.update(path, (n) => n + 1, ifAbsent: () => 1);
      return {'id': id, 'path': path, ...info.fields};
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  });

  Future<MediaRecord> artworkReference(String imageId) => _exclusive(() async {
    final row = _artwork(imageId);
    final path = row['path'] as String;
    if (row['mime'] == 'image/avif') throw _unsupportedReference;
    if (await resolve(path).length() > referenceLimit) {
      throw _tooLarge(referenceLimit);
    }
    _pins.update(path, (n) => n + 1, ifAbsent: () => 1);
    return _referenceFields(row);
  });

  MediaRecord _artwork(String id) =>
      store.get('images', id) ??
      (throw const MediaException('作品已移除。', 'This artwork has been removed.'));

  Future<void> favorite(String imageId, bool value) => _exclusive(() async {
    final row = _artwork(imageId);
    await store.put('images', imageId, {...row, 'favorite': value});
  });

  Future<void> deleteArtworks(Iterable<String> ids) => _exclusive(() async {
    final keys = ids.toSet();
    if (keys.length > 100) throw ArgumentError('Select at most 100 artworks');
    await store.batch([
      for (final id in keys) StoreChange.remove('images', id),
    ]);
    // Removing a row hides the artwork everywhere. Unreferenced files found
    // by the sweep ARE the retry queue if unlink fails or the process dies.
    try {
      await _sweep();
      cleanupPending = false;
    } on FileSystemException {
      cleanupPending = true;
      throw const MediaException(
        '作品已移除。部分本地文件待下次启动清理。',
        'Artworks removed. Some files are awaiting cleanup at next startup.',
      );
    }
  });

  /// Boot only: replay validated intents before the studio reconciles its own
  /// item states. Unjournaled complete stages are owned by the coordinator.
  Future<void> recover() => _exclusive(() async {
    for (final row in store.all('mediaWrites')) {
      try {
        await _finish(row, verify: true);
      } catch (_) {
        // Quarantine in place: a single missing/invalid file must not prevent
        // booting or force regeneration of this or any other paid result.
        _deferred.add(row['id'].toString());
      }
    }
    try {
      await _sweep(cleanStages: true);
      cleanupPending = false;
    } on FileSystemException {
      cleanupPending = true;
    } on ArgumentError {
      // Do not follow unexpected links during startup cleanup.
      cleanupPending = true;
    }
  });

  // In-memory picker handoffs survive unrelated cleanup until attached or
  // explicitly released. Across a restart only durable owners should survive.
  void releaseReference(String path) {
    final count = _pins[path] ?? 0;
    if (count <= 1) {
      _pins.remove(path);
    } else {
      _pins[path] = count - 1;
    }
  }

  Future<void> collectOrphans() => _exclusive(() async {
    try {
      await _sweep();
      cleanupPending = false;
    } catch (_) {
      cleanupPending = true;
      rethrow;
    }
  });

  Future<void> _sweep({bool cleanStages = false}) async {
    final keep = <String>{};
    void visit(dynamic v) {
      if (v is Map) {
        final p = v['path'];
        if (p is String) keep.add(p);
        for (final child in v.values) {
          visit(child);
        }
      } else if (v is List) {
        for (final child in v) {
          visit(child);
        }
      }
    }

    for (final bucket in store.buckets) {
      for (final row in store.all(bucket)) {
        if (bucket == 'images' || bucket == 'mediaWrites') {
          visit(row['references']);
        } else {
          visit(row);
        }
      }
    }
    for (final bucket in ['images', 'mediaWrites']) {
      for (final row in store.all(bucket)) {
        final p = row['path'];
        if (p is String) keep.add(p);
        if (bucket == 'mediaWrites') {
          // If the journal path itself is damaged, keep every possible original.
          for (final ext in _resultExtensions) {
            keep.add('images/${row['id']}.$ext');
          }
        }
      }
    }
    keep.addAll(_pins.keys);
    for (final dir in ['images', 'references']) {
      await for (final f in _files(dir)) {
        final name = f.uri.pathSegments.last;
        if (!keep.contains('$dir/$name')) {
          await f.delete();
          final thumb = resolve('cache/$dir-$name.png');
          if (await thumb.exists()) await thumb.delete();
        }
      }
    }
    if (cleanStages) {
      final thumbnails = {
        for (final p in keep) '${p.replaceFirst('/', '-')}.png',
      };
      await for (final f in _files('cache')) {
        if (!thumbnails.contains(f.uri.pathSegments.last)) await f.delete();
      }
      final items = {
        for (final bucket in ['items', 'mediaWrites'])
          for (final e in store.all(bucket)) e['id'],
      };
      await for (final f in _files('staging')) {
        final name = f.uri.pathSegments.last;
        // Complete stages belong to persisted items. The coordinator may still
        // need them even if the last recorded status is interrupted/failed.
        if (!name.endsWith('.part') ||
            !items.contains(name.substring(0, name.length - 5))) {
          await f.delete();
        }
      }
    }
  }

  Future<File> thumbnail(String path) => _exclusive(() async {
    final source = resolve(path);
    if (!(path.startsWith('images/') || path.startsWith('references/'))) {
      throw ArgumentError('Not an original');
    }
    final target = await _location('cache/${path.replaceFirst('/', '-')}.png');
    if (!await target.exists()) {
      final info = await _inspect(source, resultLimit, thumbnail: true);
      final tmp = File('${target.path}.tmp');
      try {
        await tmp.writeAsBytes(info.preview!, flush: true);
        await tmp.rename(target.path);
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    }
    return target;
  });

  Future<int> usageBytes() => _exclusive(() async {
    var bytes = 0;
    for (final dir in _dirs) {
      await for (final f in _files(dir)) {
        bytes += await f.length();
      }
    }
    return bytes;
  });

  Stream<File> _files(String name) async* {
    final dir = resolve('$name/placeholder').parent;
    if (!await dir.exists()) return;
    await for (final item in dir.list(followLinks: false)) {
      if (item is File) yield item;
    }
  }

  // Pin the cached original until the caller has committed its own owner.
  Future<MediaRecord?> cachedReference(String hash) => _exclusive(() async {
    final row = store.get('galleryCache', hash);
    if (row == null) return null;
    final ref = row['reference'] as MediaRecord;
    final path = ref['path'] as String;
    if (!await resolve(path).exists()) return null;
    _pins.update(path, (n) => n + 1, ifAbsent: () => 1);
    return ref;
  });

  Future<void> clearCache() => _exclusive(() async {
    final cached = store.all('galleryCache');
    if (cached.isNotEmpty) {
      await store.batch([
        for (final row in cached) StoreChange.remove('galleryCache', row['id']),
      ]);
      await _sweep();
    }
    await for (final f in _files('cache')) {
      await f.delete();
    }
  });

  Future<Map<String, String>> _exportArgs(String id) async {
    final row = _artwork(id);
    final f = resolve(row['path'] as String);
    if (!await f.exists()) {
      throw const MediaException(
        '找不到原图，请检查本地存储。',
        'Original file missing. Check local storage.',
      );
    }
    final name =
        'iris-${id.substring(0, math.min(8, id.length))}.${f.path.split('.').last}';
    return {'path': f.path, 'name': name, 'mime': row['mime'] as String};
  }

  Future<bool> _export(String id, String method) async {
    final result = await _channel.invokeMethod<bool>(
      method,
      await _exportArgs(id),
    );
    if (result == null) {
      throw const MediaException(
        '系统未确认写入。',
        'The system did not confirm the write.',
      );
    }
    return result;
  }

  Future<bool> saveToGallery(String id) => _export(id, 'saveToGallery');
  Future<bool> exportFile(String id) => _export(id, 'exportFile');
  Future<ShareResult> share(String id, {Rect? origin}) async {
    final args = await _exportArgs(id);
    return SharePlus.instance.share(
      ShareParams(
        files: [XFile(args['path']!, mimeType: args['mime'])],
        fileNameOverrides: [args['name']!],
        sharePositionOrigin: origin,
      ),
    );
  }
}
