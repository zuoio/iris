import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';

final _entropy = Random.secure();
String newId() => List.generate(
  16,
  (_) => _entropy.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

typedef RecordMap = Map<String, dynamic>;

class StoreChange {
  const StoreChange.put(this.bucket, this.id, RecordMap record)
    : value = record;
  const StoreChange.remove(this.bucket, this.id) : value = null;
  final String bucket;
  final String id;
  final RecordMap? value;
}

class _Database extends GeneratedDatabase {
  _Database(super.executor);
  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => customStatement(
      'CREATE TABLE records (bucket TEXT NOT NULL, id TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(bucket,id)) WITHOUT ROWID',
    ),
  );
}

/// Only metadata goes here. Private image bytes and credentials have separate stores.
class IrisStore extends ChangeNotifier {
  IrisStore._(this._db);
  final _Database _db;
  final _cache = <String, Map<String, String>>{};
  Future<void> _tail = Future.value();
  bool _closed = false;

  static Future<IrisStore> open(Directory root) async {
    await root.create(recursive: true);
    return _load(
      NativeDatabase.createInBackground(File('${root.path}/iris.sqlite')),
    );
  }

  static Future<IrisStore> memory() => _load(NativeDatabase.memory());
  static Future<IrisStore> _load(QueryExecutor executor) async {
    final store = IrisStore._(_Database(executor));
    try {
      for (final row
          in await store._db
              .customSelect('SELECT bucket,id,payload FROM records')
              .get()) {
        (store._cache[row.read<String>('bucket')] ??= {})[row.read<String>(
          'id',
        )] = row.read<String>(
          'payload',
        );
      }
      return store;
    } catch (_) {
      await store._db.close();
      rethrow;
    }
  }

  RecordMap _decode(String json) => jsonDecode(json) as RecordMap;
  List<RecordMap> all(String bucket) => [
    for (final text in _cache[bucket]?.values ?? const <String>[])
      _decode(text),
  ];
  Iterable<String> get buckets => List.unmodifiable(_cache.keys);
  RecordMap? get(String bucket, String id) {
    final text = _cache[bucket]?[id];
    return text == null ? null : _decode(text);
  }

  Future<void> put(String bucket, String id, RecordMap value) =>
      batch([StoreChange.put(bucket, id, value)]);
  Future<void> remove(String bucket, String id) =>
      batch([StoreChange.remove(bucket, id)]);

  /// Snapshot before awaiting and publish only after commit. A rejected transaction must not poison the queue.
  Future<void> batch(List<StoreChange> changes) {
    if (_closed) return Future.error(StateError('Store closed'));
    if (changes.isEmpty) return Future.value();
    final rows = [
      for (final c in changes)
        (
          bucket: c.bucket,
          id: c.id,
          text: c.value == null ? null : jsonEncode({...c.value!, 'id': c.id}),
        ),
    ];
    final operation = _tail.then((_) async {
      await _db.transaction(() async {
        for (final r in rows) {
          if (r.text == null) {
            await _db.customStatement(
              'DELETE FROM records WHERE bucket=? AND id=?',
              [r.bucket, r.id],
            );
          } else {
            await _db.customStatement(
              'INSERT INTO records(bucket,id,payload) VALUES(?,?,?) ON CONFLICT(bucket,id) DO UPDATE SET payload=excluded.payload',
              [r.bucket, r.id, r.text],
            );
          }
        }
      });
      for (final r in rows) {
        if (r.text == null) {
          _cache[r.bucket]?.remove(r.id);
        } else {
          (_cache[r.bucket] ??= {})[r.id] = r.text!;
        }
      }
      if (!_closed) notifyListeners();
    });
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _tail;
    await _db.close();
    dispose();
  }
}
