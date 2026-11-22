import 'package:flutter/foundation.dart';
import 'package:iris_mobile/core/store.dart';

// WidgetTester advances a fake clock. Keep disk work out of that zone: the
// coordinator suite independently exercises the identical API against SQLite.
class WidgetStore extends ChangeNotifier implements IrisStore {
  final _rows = <String, Map<String, RecordMap>>{};
  @override
  Iterable<String> get buckets => _rows.keys;
  @override
  List<RecordMap> all(String bucket) => _rows[bucket]?.values.toList() ?? [];
  @override
  RecordMap? get(String bucket, String id) => _rows[bucket]?[id];
  @override
  Future<void> put(String bucket, String id, RecordMap record) =>
      batch([StoreChange.put(bucket, id, record)]);
  @override
  Future<void> remove(String bucket, String id) =>
      batch([StoreChange.remove(bucket, id)]);
  @override
  Future<void> batch(List<StoreChange> changes) async {
    for (final change in changes) {
      final bucket = _rows.putIfAbsent(change.bucket, () => {});
      final value = change.value;
      if (value == null) {
        bucket.remove(change.id);
      } else {
        bucket[change.id] = {...value, 'id': change.id};
      }
    }
    notifyListeners();
  }

  @override
  Future<void> close() async {
    dispose();
  }
}
