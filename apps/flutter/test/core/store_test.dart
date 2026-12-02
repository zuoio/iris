import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';

void main() {
  test(
    'commits a batch once, serializes writes and isolates nested snapshots',
    () async {
      final store = await IrisStore.memory();
      addTearDown(store.close);
      var notifications = 0;
      store.addListener(() => notifications++);
      final nested = <String, dynamic>{
        'nested': [1],
      };
      final first = store.batch([
        StoreChange.put('drafts', 'a', nested),
        const StoreChange.put('tasks', 'b', {'state': 'queued'}),
      ]);
      (nested['nested'] as List).add(2);
      await first;
      expect(notifications, 1);
      final draft = store.get('drafts', 'a')!;
      (draft['nested'] as List).add(3);
      expect(store.get('drafts', 'a')!['nested'], [1]);
      await Future.wait([
        store.remove('tasks', 'b'),
        store.put('tasks', 'b', {'state': 'done'}),
      ]);
      expect(store.get('tasks', 'b')?['state'], 'done');
      expect(store.buckets, containsAll(['tasks', 'drafts']));
    },
  );
  test(
    'reopens the database without resetting data or duplicating IDs',
    () async {
      final root = await Directory.systemTemp.createTemp('iris-store-test-');
      try {
        final first = await IrisStore.open(root);
        await first.put('images', 'id', {'value': 5});
        await first.close();
        final second = await IrisStore.open(root);
        expect(second.all('images'), [
          {'value': 5, 'id': 'id'},
        ]);
        await second.close();
      } finally {
        await root.delete(recursive: true);
      }
    },
  );
}
