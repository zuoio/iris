import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late IrisStore db;
  late StudioController c;
  late File photo;
  Future<void> boot() async {
    db = await IrisStore.open(root);
    final media = MediaLibrary(db, root);
    c = StudioController(db, ProviderService(db), media);
    await media.recover();
    await c.initialize();
  }

  Future<void> restart() async {
    c.dispose();
    await db.close();
    await boot();
  }

  Future<void> session(String id) async {
    await db.put('sessions', id, {'title': id, 'sequence': 1, 'updatedAt': 1});
    await c.openSession(id);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('iris-picker-');
    photo = File('${root.path}/selected.png');
    await photo.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4r8TwHwAFZgIhV6ypwQAAAABJRU5ErkJggg==',
      ),
    );
    await boot();
  });
  tearDown(() async {
    c.dispose();
    await db.close();
    await root.delete(recursive: true);
  });

  for (final history in [false, true]) {
    test(
      'restart appends only to the unchanged ${history ? 'history' : 'fresh'} draft',
      () async {
        final freshOwner = c.activeId;
        if (history) {
          await c.setPrompt('other composer');
          await session('original');
        }
        final owner = c.activeId;
        await c.setPrompt('before picker');
        await c.setSettings({'ratio': '3:2'});
        final token = await c.beginPicker();
        await restart();
        expect(c.activeId, freshOwner);
        expect(c.prompt, history ? 'other composer' : 'before picker');
        expect(c.hasRecovery, isFalse);
        expect(c.pendingPickerToken, token);
        await c.openSession(null);
        await c.finishPicker(c.pendingPickerToken, [photo]);
        expect(c.recoveredAttachments, isEmpty);
        if (history) {
          expect(c.prompt, 'other composer');
          expect(c.references, isEmpty);
          await c.openSession(owner);
        }
        expect(c.prompt, 'before picker');
        expect(c.settings['ratio'], '3:2');
        expect(c.references.single['mime'], 'image/png');
        expect(
          await c.library.resolve(c.references.single['path']).exists(),
          isTrue,
        );
        expect(c.pendingPickerToken, isNull);
        expect(db.all('items'), isEmpty);
      },
    );
  }
  test('edited or deleted owner falls back without overwriting the current draft or previous recovery', () async {
    await session('original');
    await c.setPrompt('old');
    final first = await c.beginPicker();
    await c.setPrompt('changed');
    await restart();
    await c.setPrompt('unrelated');
    await c.finishPicker(first, [photo]);
    expect(c.prompt, 'unrelated');
    expect(c.references, isEmpty);
    expect(c.recoveredAttachments.length, 1);
    await c.openSession('original');
    expect(c.prompt, 'changed');
    expect(c.references, isEmpty);
    final second = await c.beginPicker();
    await c.deleteSession('original');
    await restart();
    await c.finishPicker(second, [photo]);
    expect(db.get('sessions', 'original'), isNull);
    expect(db.get('drafts', 'original'), isNull);
    expect(c.recoveredAttachments.length, 2);
    expect(c.hasRecovery, isFalse);
    expect(c.prompt, 'unrelated');
    expect(c.references, isEmpty);
  });
  test('a picker-only composer reopens; reference-only draft survives another restart', () async {
    final owner = c.activeId;
    await c.setSettings({'ratio': '3:2'});
    final token = await c.beginPicker();
    await restart();
    expect(c.activeId, owner);
    await c.finishPicker(token, [photo]);
    final refs = c.references;
    expect(refs, hasLength(1));
    await restart();
    expect(c.activeId, owner);
    expect(c.prompt, isEmpty);
    expect(c.references, refs);
    expect(c.settings['ratio'], '3:2');
    expect(c.history, isEmpty);
    expect(c.recoveredAttachments, isEmpty);
    expect(db.all('items'), isEmpty);
  });
  test(
    'restoring the owner does not revive a picker invalidated by an edit',
    () async {
      final owner = c.activeId;
      await c.setPrompt('original');
      final token = await c.beginPicker();
      await c.setPrompt('edited');
      await c.setPrompt('original');
      await restart();
      expect(c.activeId, owner);
      await c.finishPicker(token, [photo]);
      expect(c.pendingPickerToken, isNull);
      expect(c.prompt, 'original');
      expect(c.references, isEmpty);
      expect(c.recoveredAttachments, hasLength(1));
      await restart();
      expect(c.references, isEmpty);
      await c.acceptPickerResult();
      expect(c.references, hasLength(1));
      expect(c.recoveredAttachments, isEmpty);
      expect(db.all('items'), isEmpty);
    },
  );
  test('late callbacks cannot clear a newer token; cancellation removes only empty picker anchors', () async {
    final first = await c.beginPicker(), second = await c.beginPicker();
    await c.finishPicker(first, []);
    expect(c.pendingPickerToken, second);
    await c.finishPicker(first, [photo]);
    expect(c.pendingPickerToken, second);
    expect(c.references, isEmpty);
    expect(c.recoveredAttachments.length, 1);
    await restart();
    await c.finishPicker(c.pendingPickerToken, []);
    expect(c.pendingPickerToken, isNull);
    expect(c.hasRecovery, isFalse);
    expect(c.recoveredAttachments.length, 1);
    await c.setPrompt('keep this');
    final token = await c.beginPicker();
    await c.finishPicker(token, []);
    expect(c.prompt, 'keep this');
    expect(c.recoveredAttachments.length, 1);
  });
}
