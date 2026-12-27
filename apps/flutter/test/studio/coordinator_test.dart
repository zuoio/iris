import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/gallery/catalog.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/studio/studio.dart';

import '../library/generated_image.dart';

// Inject a transaction failure at the store boundary, not in the transport.
class _FaultStore extends ChangeNotifier implements IrisStore {
  _FaultStore(this.backing) {
    backing.addListener(notifyListeners);
  }
  final IrisStore backing;
  bool rejectEnqueue = false, rejectClaim = false;
  @override
  Iterable<String> get buckets => backing.buckets;
  @override
  List<RecordMap> all(String bucket) => backing.all(bucket);
  @override
  RecordMap? get(String bucket, String id) => backing.get(bucket, id);
  @override
  Future<void> put(String bucket, String id, RecordMap value) =>
      batch([StoreChange.put(bucket, id, value)]);
  @override
  Future<void> remove(String bucket, String id) =>
      batch([StoreChange.remove(bucket, id)]);
  @override
  Future<void> batch(List<StoreChange> changes) {
    if (changes.any(
      (c) =>
          (rejectEnqueue && c.bucket == 'batches') ||
          (rejectClaim &&
              c.bucket == 'items' &&
              c.value?['status'] == 'sending'),
    )) {
      return Future.error(
        const FileSystemException('Injected transaction failure'),
      );
    }
    return backing.batch(changes);
  }

  @override
  void dispose() {
    backing.removeListener(notifyListeners);
    super.dispose();
  }

  @override
  Future<void> close() async {
    dispose();
  }
}

class _Call {
  _Call(this.metadata, this.file);
  final StudioRow metadata;
  final File file;
  final done = Completer<void>();
}

class _Provider extends ProviderService {
  _Provider(super.store);
  final calls = <_Call>[];
  int pending = 0, peak = 0, downloads = 0;
  bool downloadAvailable = true, failPreflight = false;
  final gatedPreflight = <String, Completer<void>>{};
  @override
  bool canRetryDownload(File destination) => downloadAvailable;
  @override
  Future<File> retryStagedDownload({required File destination}) async {
    downloads++;
    return destination.writeAsBytes([2], flush: true);
  }

  @override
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
    await gatedPreflight[providerId]?.future;
    if (failPreflight) throw const GenerationFailure('credentialUnavailable');
    await authorizeDispatch?.call();
    final call = _Call({
      'providerId': providerId,
      'expectedBaseUrl': expectedBaseUrl,
      'model': model,
      'prompt': prompt,
      'size': size,
      'quality': quality,
      'references': [for (final f in references) f.path],
      'editField': editField,
    }, destination);
    calls.add(call);
    pending++;
    if (pending > peak) peak = pending;
    try {
      await call.done.future;
      return await destination.writeAsBytes([42], flush: true);
    } finally {
      pending--;
    }
  }
}

class _Media extends MediaLibrary {
  _Media(super.store, super.root);
  bool failSave = false, invalidStage = false;
  @override
  Future<StudioRow> saveResult(
    String itemId,
    File staged,
    StudioRow metadata,
  ) async {
    if (failSave) throw const FileSystemException();
    if (invalidStage) {
      throw const MediaValidationException('图片损坏。', 'Image is corrupt.');
    }
    if (!await staged.exists()) throw StateError('Missing stage');
    final row = {
      ...metadata,
      'id': itemId,
      'width': 1,
      'height': 1,
      'mime': 'image/png',
      'path': 'images/$itemId.png',
      'favorite': false,
    };
    await store.put('images', itemId, row);
    await staged.delete();
    return row;
  }
}

Future<void> until(bool Function() condition) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 5)) {
      fail('Timed out waiting for studio state');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Matcher code(String value) =>
    throwsA(isA<StudioError>().having((e) => e.code, 'code', value));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('all 21 sizes match shared/constants.ts computeSize output', () {
    final expected = jsonDecode(
      File('test/studio/web_sizes.json').readAsStringSync(),
    ) as Map;
    for (final ratio in studioRatios) {
      expect(
        [
          for (final resolution in studioResolutions)
            studioSize(ratio, resolution),
        ],
        expected[ratio],
        reason: ratio,
      );
    }
  });
  late IrisStore db;
  late _Provider provider;
  late Directory root;
  late _Media media;
  late StudioController c;
  setUp(() async {
    db = await IrisStore.memory();
    root = await Directory.systemTemp.createTemp('iris-studio-');
    provider = _Provider(db);
    media = _Media(db, root);
    c = StudioController(db, provider, media);
    await db.put('providers', 'a', {
      'name': 'North',
      'enabled': true,
      'baseUrl': 'https://north.invalid/v1',
      'models': ['same'],
      'editField': 'input',
      'rpm': 20,
    });
    await db.put('providers', 'b', {
      'name': 'South',
      'enabled': true,
      'baseUrl': 'https://south.invalid/v2',
      'models': ['same'],
    });
    await c.initialize();
  });
  tearDown(() async {
    c.dispose();
    await db.close();
    await root.delete(recursive: true);
  });
  Future<void> submit(String prompt, int count) async {
    await c.setPrompt(prompt);
    await c.setSettings({'count': count});
    await c.submit();
  }

  Future<String> seedItem(
    String status, {
    String? session,
    String batch = 'batch',
    String? id,
  }) async {
    final s = session ?? c.activeId;
    id ??= newId();
    await db.batch([
      StoreChange.put('sessions', s, {
        'title': 'Session',
        'sequence': 1,
        'updatedAt': 1,
      }),
      StoreChange.put('batches', batch, {
        'sessionId': s,
        'sequence': 1,
        'createdAt': 1,
        'prompt': 'old',
        'references': [],
        'providerId': 'a',
        'expectedBaseUrl': 'https://north.invalid/v1',
        'model': 'same',
        'providerName': 'North',
        'quality': 'auto',
        'size': '1024x1024',
        'ratio': '1:1',
        'resolution': '1k',
      }),
      StoreChange.put('items', id, {
        'sessionId': s,
        'batchId': batch,
        'status': status,
        'index': 0,
        if (status != 'queued') 'startedAt': 100,
      }),
    ]);
    return id;
  }

  test(
    'background startup failure preserves the draft without sending',
    () async {
      c.dispose();
      final protection = <bool>[];
      c = StudioController(
        db,
        provider,
        media,
        protectGeneration: (active) async {
          protection.add(active);
          if (active) throw StateError('simulated service launch rejection');
        },
      );
      await c.initialize();
      await c.setPrompt('keep this prompt');
      await expectLater(c.submit(), code('backgroundUnavailable'));
      expect(c.prompt, 'keep this prompt');
      expect(db.all('items'), isEmpty);
      expect(provider.calls, isEmpty);
      expect(protection, [true, false]);
    },
  );

  test(
    'new title uses the first 15 graphemes of the single-line prompt',
    () async {
      const prompt = '  春日\r\n Iris\t工作室e\u0301海边👩🏽‍🎨余下的文字  ';
      const title = '春日 Iris 工作室e\u0301海边👩🏽‍🎨';
      final id = c.activeId;
      await submit(prompt, 1);
      expect(db.get('sessions', id)!['title'], title);
      expect(c.batches.single['prompt'], prompt);
      await until(() => provider.calls.isNotEmpty);
      provider.calls.single.done.complete();
      await until(() => !c.busy(id));

      await submit('另一条提示词', 1);
      expect(db.get('sessions', id)!['title'], title);
      await until(() => provider.calls.length == 2);
      provider.calls.last.done.complete();
      await until(() => !c.busy(id));
    },
  );

  test(
    'a follow-up preserves an existing manual title longer than 15 graphemes',
    () async {
      const id = 'history';
      const title = '手动命名的创作合集 · Autumn Sketchbook';
      await seedItem('success', session: id);
      await c.rename(id, title);
      await c.openSession(id);
      await submit('不要用这条提示词替换标题', 1);
      expect(db.get('sessions', id)!['title'], title);
      await until(() => provider.calls.isNotEmpty);
      provider.calls.single.done.complete();
      await until(() => !c.busy(id));
    },
  );

  test(
    'failed enqueue preserves draft; failed durable claim never calls provider',
    () async {
      c.dispose();
      final fault = _FaultStore(db);
      c = StudioController(fault, provider, media);
      await c.setPrompt('keep me');
      fault.rejectEnqueue = true;
      await expectLater(c.submit(), throwsA(isA<FileSystemException>()));
      expect(c.prompt, 'keep me');
      expect(c.history, isEmpty);
      expect(db.all('items'), isEmpty);
      expect(provider.calls, isEmpty);
      fault.rejectEnqueue = false;
      fault.rejectClaim = true;
      await c.submit();
      await until(() => !c.busy(c.activeId));
      expect(c.prompt, '');
      expect(db.all('items').single['status'], 'notSent');
      expect(provider.calls, isEmpty);
      c.dispose();
      await fault.close();
      c = StudioController(db, provider, media);
    },
  );
  test(
    'local preflight failure does not claim a slot in the RPM window',
    () async {
      provider.failPreflight = true;
      await submit('missing local credential', 1);
      await until(() => !c.busy(c.activeId));
      final failed = db.all('items').single;
      expect(failed['status'], 'failed');
      expect(failed['startedAt'], isNull);
      expect(db.get(providerDispatchBucket, 'a'), isNull);
      expect(provider.calls, isEmpty);
      provider.failPreflight = false;
      await c.retry(failed['id']);
      await until(() => provider.calls.length == 1);
      expect(db.get(providerDispatchBucket, 'a')!['times'], hasLength(1));
      provider.calls.single.done.complete();
      await until(() => !c.busy(c.activeId));
    },
  );

  test('legacy RPM is 3; same-session followups skip a blocked provider and retry counts as one new dispatch', () async {
    c.dispose();
    int now = 100000;
    c = StudioController(db, provider, media, dispatchNow: () => now);
    await c.initialize();
    final a = db.get('providers', 'a')!..remove('rpm');
    await db.put('providers', 'a', a);
    expect(provider.entries.firstWhere((p) => p.id == 'a').rpm, 3);
    final session = c.activeId;
    await submit('A batch', 4);
    final aIds = c
        .items(c.batches.single['id'])
        .map((r) => r['id'] as String)
        .toList();
    await until(() => provider.calls.length == 3);
    expect(
      c.generationQueue.where((r) => r.status == 'queued').single.id,
      aIds.last,
    );
    provider.calls[0].done.completeError(
      const GenerationFailure('upstreamAuth'),
    );
    await until(() => db.get('items', aIds.first)!['status'] == 'failed');
    final first = db.get('items', aIds.first)!;
    expect(first['status'], 'failed');
    await c.retry(aIds.first);
    await expectLater(c.retry(aIds.first), code('busy'));

    await c.setSettings({'providerId': 'b', 'model': 'same'});
    await submit('B follow-up', 1);
    expect(c.activeId, session);
    expect(c.history.length, 1);
    expect(c.batches.map((b) => b['prompt']), ['A batch', 'B follow-up']);
    expect(db.get('items', aIds.last)!['startedAt'], isNull);
    await until(() => provider.calls.length == 4);
    provider.calls[1].done.complete();
    expect(provider.calls[3].metadata['providerId'], 'b');
    provider.calls[2].done.complete();
    provider.calls[3].done.complete();
    await until(() => db.all('images').length == 3);
    expect(db.get(providerDispatchBucket, 'a')!['times'], [now, now, now]);
    expect(db.get(providerDispatchBucket, 'b')!['times'], [now]);

    now += 59999;
    await db.put('providers', 'a', {...a, 'name': 'Edited'});
    expect(provider.calls.length, 4);
    // The next expiry wakes the pump even with all workers idle. Move the
    // injected clock to the exact rolling-window boundary before it fires.
    now++;
    await until(() => provider.calls.length == 6);
    expect(provider.calls[4].file.path, endsWith('${aIds.last}.part'));
    expect(provider.calls[5].file.path, endsWith('${aIds.first}.part'));
    expect(
      db.get('items', aIds.first)!['attemptId'],
      isNot(first['attemptId']),
    );
    expect(db.get('items', aIds.first)!['startedAt'], now);
    expect(db.get(providerDispatchBucket, 'a')!['times'], [now, now]);
    provider.calls[4].done.complete();
    provider.calls[5].done.complete();
    await until(() => !c.busy(session));
  });

  test(
    'a recently dispatched attempt still counts after a SQLite reopen',
    () async {
      final diskRoot = Directory('${root.path}/reopen');
      var disk = await IrisStore.open(diskRoot);
      c.dispose();
      int now = 100000;
      provider = _Provider(disk);
      c = StudioController(
        disk,
        provider,
        _Media(disk, diskRoot),
        dispatchNow: () => now,
      );
      final a = {...db.get('providers', 'a')!, 'rpm': 1};
      await disk.put('providers', 'a', a);
      await c.initialize();
      await submit('first', 1);
      await until(() => provider.calls.length == 1);
      provider.calls.single.done.complete();
      await until(() => !c.busy(c.activeId));
      c.dispose();
      await disk.close();
      disk = await IrisStore.open(diskRoot);
      provider = _Provider(disk);
      c = StudioController(
        disk,
        provider,
        _Media(disk, diskRoot),
        dispatchNow: () => now,
      );
      try {
        await c.initialize();
        await submit('second', 1);
        expect(provider.calls, isEmpty);
        expect(c.items(c.batches.single['id']).single['status'], 'queued');
        now += 60000;
        await disk.put('providers', 'a', a);
        await until(() => provider.calls.length == 1);
        provider.calls.single.done.complete();
        await until(() => !c.busy(c.activeId));
      } finally {
        c.dispose();
        await disk.close();
        c = StudioController(db, _Provider(db), media);
      }
    },
  );

  test('each provider dispatches four images while the other is still running', () async {
    final a = db.get('providers', 'a')!;
    await db.put('providers', 'a', {...a, 'rpm': 4});
    await db.put('providers', 'b', {...db.get('providers', 'b')!, 'rpm': 4});
    await submit('A batch', 4);
    await until(() => provider.calls.length == 4);
    await submit('A waiting', 1);
    await c.setSettings({'providerId': 'b', 'model': 'same'});
    await submit('B batch', 4);
    await until(() => provider.calls.length == 8);
    expect(provider.peak, 8);
    expect(provider.calls.map((r) => r.metadata['providerId']), [
      'a',
      'a',
      'a',
      'a',
      'b',
      'b',
      'b',
      'b',
    ]);
    expect(
      c.generationQueue.where((r) => r.status == 'queued').single.prompt,
      'A waiting',
    );
    for (final id in ['a', 'b']) {
      expect(db.get(providerDispatchBucket, id)!['times'], hasLength(4));
    }
    // Raising A's limit wakes only its own queue, before any response arrives.
    await db.put('providers', 'a', {...a, 'rpm': 5});
    await until(() => provider.calls.length == 9);
    expect(provider.calls.last.metadata['prompt'], 'A waiting');
    for (final call in provider.calls) {
      call.done.complete();
    }
    await until(() => !c.busy(c.activeId));
    expect(db.all('images'), hasLength(9));
  });
  test('a stalled preflight cannot block a different provider or bypass a lower RPM', () async {
    final gate = provider.gatedPreflight['a'] = Completer<void>();
    await submit('A', 2);
    await c.setSettings({'providerId': 'b', 'model': 'same'});
    await submit('B', 1);
    await until(() => provider.calls.length == 1);
    expect(provider.calls.single.metadata['providerId'], 'b');
    expect(db.get(providerDispatchBucket, 'a'), isNull);
    await db.put('providers', 'a', {...db.get('providers', 'a')!, 'rpm': 1});
    gate.complete();
    await until(() => provider.calls.length == 2);
    expect(
      c.generationQueue.where((r) => r.status == 'queued').single.prompt,
      'A',
    );
    await c.deleteSession(c.activeId);
    for (final call in provider.calls) {
      call.done.complete();
    }
    await until(() => db.all('items').isEmpty);
    expect(provider.calls, hasLength(2));
  });
  test('sessions share their provider RPM; replies stay distinct with no duplicate sends', () async {
    final first = c.activeId;
    await submit('one', 1);
    await until(() => provider.calls.length == 1);
    await expectLater(c.submit(), code('prompt'));
    final start = db.all('items').single['startedAt'];
    await c.openSession(null);
    final second = c.activeId;
    await submit('many', 4);
    await until(() => provider.calls.length == 5);
    expect(c.batches.length, 1);
    expect(
      c.items(c.batches.single['id']).every((r) => r['startedAt'] != null),
      isTrue,
    );
    await c.openSession(first);
    expect(c.items(c.batches.single['id']).single['startedAt'], start);
    provider.calls[0].done.complete();
    provider.calls[1].done.completeError(
      const GenerationFailure('upstreamAuth'),
    );
    for (final call in provider.calls.skip(2)) {
      call.done.complete();
    }
    await until(() => !c.busy(second) && !c.busy(first));
    expect(provider.peak, 5);
    expect(db.all('images').length, 4);
    await c.openSession(second);
    expect(c.items(c.batches.single['id']).map(c.status), [
      'failed',
      'success',
      'success',
      'success',
    ]);
  });
  test(
    'delete stops queued items but a late response reaches only the library',
    () async {
      final id = c.activeId;
      await db.put('providers', 'a', {...db.get('providers', 'a')!, 'rpm': 2});
      await submit('late', 4);
      await until(() => provider.calls.length == 2);
      await c.deleteSession(id);
      expect(c.activeId, isNot(id));
      expect(c.history, isEmpty);
      expect(db.all('items').length, 2);
      for (final call in provider.calls) {
        call.done.complete();
      }
      await until(() => db.all('items').isEmpty);
      expect(db.all('images').length, 2);
      expect(db.all('batches'), isEmpty);
      expect(c.history, isEmpty);
      expect(provider.calls.length, 2);
    },
  );
  test('cold launch reconciles queued, ambiguous, staged and committed items without network', () async {
    final queued = await seedItem('queued'),
        unknown = await seedItem('sending'),
        staged = await seedItem('sending'),
        indexed = await seedItem('saving');
    await (await media.staging(staged)).writeAsBytes([1]);
    await db.put('images', indexed, {});
    c.dispose();
    c = StudioController(db, provider, media);
    await c.initialize();
    await c.initialize();
    expect(db.get('items', queued)!['status'], 'notSent');
    expect(db.get('items', unknown)!['status'], 'uncertain');
    expect(db.get('items', staged)!['status'], 'success');
    expect(db.get('items', indexed)!['status'], 'success');
    expect(provider.calls, isEmpty);
    await expectLater(c.retry(unknown), code('billing'));
  });
  test(
    'generation sends reordered files without changing gallery picks or prompt',
    () async {
      for (final kind in [MaterialKind.person, MaterialKind.pose]) {
        final photo = await File('${root.path}/${kind.name}.png')
            .writeAsBytes(png(width: 12 + kind.index));
        final token = await c.beginGalleryPicker(kind, kind.name, '');
        await c.finishPicker(token, [photo]);
        final item = c.gallery.uploads.singleWhere((v) => v.kind == kind);
        await c.gallery.remember(kind, item);
      }
      final picks = c.gallery.selection(null);
      await c.startGallery(picks, r'$person.image $pose.image', null);
      final order = c.references.reversed
          .map((r) => media.resolve(r['path']).path)
          .toList();
      await c.moveRef(0, 1);
      await c.submit();
      await until(() => provider.calls.isNotEmpty);
      final call = provider.calls.single;
      call.done.complete();
      await until(() => !c.busy(c.activeId));
      expect(call.metadata['references'], order);
      expect(call.metadata['prompt'], '图1 图2');
      expect(c.references, isEmpty);
      expect(
        c.gallery.selection(null).map((k, v) => MapEntry(k, v.id)),
        picks.map((k, v) => MapEntry(k, v.id)),
      );
    },
  );
  test('retry pins model/provider/endpoint and references, confirms ambiguous billing and deduplicates', () async {
    final ref = media.resolve('references/r.png');
    await ref.parent.create();
    await ref.writeAsBytes([1]);
    await c.useReference({
      'path': 'references/r.png',
      'width': 1,
      'height': 1,
      'mime': 'image/png',
    });
    await c.setSettings({
      'ratio': '3:2',
      'resolution': '4k',
      'quality': 'high',
    });
    await submit(' raw prompt ', 2);
    await until(() => provider.calls.length == 2);
    expect(provider.calls.first.metadata['size'], '4096x2736');
    final snaps = provider.calls.map((e) => e.metadata).toList();
    for (final call in provider.calls) {
      call.done.completeError(
        const GenerationFailure(
          'network',
          uncertain: true,
          diagnostic: ProviderDiagnostic(null, 'socket detail'),
        ),
      );
    }
    await until(() => !c.busy(c.activeId));
    final ids = c
        .items(c.batches.first['id'])
        .map((r) => r['id'] as String)
        .toList();
    expect(c.diagnosticFor(ids.first)?.text, 'socket detail');
    expect(
      db.get('items', ids.first).toString(),
      isNot(contains('socket detail')),
    );
    final a = db.get('providers', 'a')!;
    await c.setSettings({'providerId': 'b', 'model': 'same'});
    await expectLater(c.retry(ids.first), code('billing'));
    for (final patch in [
      {'enabled': false},
      {
        'models': ['different'],
      },
      {'baseUrl': 'https://changed.invalid'},
    ]) {
      await db.put('providers', 'a', {...a, ...patch});
      await expectLater(
        c.retry(ids.first, confirmBilling: true),
        code(patch.containsKey('baseUrl') ? 'endpoint' : 'provider'),
      );
    }
    await db.remove('providers', 'a');
    await expectLater(
      c.retry(ids.first, confirmBilling: true),
      code('provider'),
    );
    await db.put('providers', 'a', {...a, 'name': 'Renamed'});
    await Future.wait(ids.map((id) => c.retry(id, confirmBilling: true)));
    await expectLater(c.retry(ids.first, confirmBilling: true), code('busy'));
    await expectLater(c.submit(), code('prompt'));
    await until(() => provider.calls.length == 4);
    expect(c.diagnosticFor(ids.first), isNull);
    expect(provider.calls[2].metadata, snaps[0]);
    expect(provider.calls[3].metadata, snaps[1]);
    provider.calls[2].done.complete();
    provider.calls[3].done.complete();
    await until(() => !c.busy(c.activeId));
    expect(db.get('images', ids.last)!['providerName'], 'North');
  });
  test(
    'cold launch and new reopen the unsent composer without sending',
    () async {
      final owner = c.activeId;
      final ref = {'path': 'references/draft.png', 'mime': 'image/png'};
      final file = media.resolve(ref['path']!);
      await file.parent.create(recursive: true);
      await file.writeAsBytes([1]);
      await c.setPrompt(' draft ');
      await c.useReference(ref);
      await c.setSettings({'providerId': 'b', 'count': 3, 'ratio': '4:3'});
      final options = c.settings;
      await db.put('sessions', 'history', {'updatedAt': 1});
      await c.openSession('history');
      await c.setPrompt('history draft');
      await c.setSettings({'providerId': 'a', 'ratio': '9:16'});
      await seedItem('queued', session: 'history');

      final saved = db.get('drafts', 'new');
      c.dispose();
      c = StudioController(db, provider, media);
      await c.initialize();
      expect(c.activeId, owner);
      expect(c.prompt, ' draft ');
      expect(c.references, [ref]);
      expect(c.settings, options);
      expect(c.hasRecovery, isFalse);
      expect(c.history.single['id'], 'history');
      expect(c.batches, isEmpty);
      expect(db.all('items').single['status'], 'notSent');
      expect(provider.calls, isEmpty);

      await c.openSession('history');
      expect(c.prompt, 'history draft');
      expect(c.settings['providerId'], 'a');
      final opening = c.openSession(null);
      await expectLater(c.discardDraft(), code('draftChanged'));
      await opening;
      await c.openSession(null);
      expect(c.activeId, owner);
      expect(c.settings, options);
      expect(db.get('drafts', 'new'), saved);
      await c.openSession('history');
      await c.deleteSession('history');
      expect(c.activeId, owner);
      expect(c.prompt, ' draft ');
      expect(await file.exists(), isTrue);
      expect(c.history, isEmpty);
      expect(provider.calls, isEmpty);
    },
  );
  test(
    'ambiguous fresh owner stays protected until explicitly recovered',
    () async {
      await seedItem('success', session: 'history');
      await db.put('drafts', 'new', {'owner': 'history', 'prompt': 'keep'});
      c.dispose();
      c = StudioController(db, provider, media);
      await c.initialize();
      expect(c.activeId, isNot('history'));
      expect(c.prompt, isEmpty);
      expect(c.hasRecovery, isTrue);
      await expectLater(c.setPrompt('overwrite'), code('protectedDraft'));
      expect(db.get('drafts', 'new')!['owner'], 'history');
      await c.restoreDraft();
      expect(c.prompt, 'keep');
      expect(c.hasRecovery, isFalse);
      expect(provider.calls, isEmpty);
    },
  );
  test(
    'empty new creation never adopts a history draft; reset keeps settings',
    () async {
      await submit('original', 1);
      await until(() => provider.calls.isNotEmpty);
      provider.calls.single.done.complete();
      await until(() => !c.busy(c.activeId));
      final session = c.activeId, batch = c.batches.single;
      final updated = c.history.single['updatedAt'];
      await c.rename(session, 'new name');
      expect(c.history.single['updatedAt'], updated);
      await c.setSettings({'ratio': '9:16'});
      await c.resetFrom(batch);
      expect(c.settings['ratio'], '9:16');
      c.dispose();
      c = StudioController(db, provider, media);
      await c.initialize();
      expect(c.activeId, isNot(session));
      expect(c.hasRecovery, isFalse);
      expect(c.prompt, '');
      expect(c.references, isEmpty);
      expect(db.get('drafts', 'new'), isNull);
      expect(provider.calls, hasLength(1));
      await c.openSession(session);
      expect(c.prompt, 'original');
      await c.discardDraft();
      expect(c.prompt, '');
      expect(db.get('drafts', session), null);
    },
  );
  test('invalid stage exits save recovery and gates regeneration behind billing confirmation', () async {
    media.invalidStage = true;
    await submit('corrupt result', 1);
    await until(() => provider.calls.isNotEmpty);
    provider.calls.single.done.complete();
    await until(() => !c.busy(c.activeId));
    final item = db.all('items').single, id = item['id'] as String;
    expect(item['status'], 'resultLost');
    expect(item['error'], 'badImage');
    expect(db.get('images', id), isNull);
    expect(await (await media.staging(id)).exists(), isFalse);
    await expectLater(c.retrySave(id), code('busy'));
    c.dispose();
    c = StudioController(db, provider, media);
    await c.initialize();
    await expectLater(c.retry(id), code('billing'));
    expect(db.get('items', id)!['status'], 'resultLost');
    expect(provider.calls, hasLength(1));
  });
  test(
    'local save and manual download recovery never issue a second POST',
    () async {
      media.failSave = true;
      await submit('save', 1);
      await until(() => provider.calls.isNotEmpty);
      provider.calls.first.done.complete();
      await until(() => !c.busy(c.activeId));
      final id = db.all('items').first['id'];
      expect(db.get('items', id)!['status'], 'saveFailed');
      expect(db.get('images', id), null);
      await expectLater(c.retry(id), code('busy'));
      media.failSave = false;
      await c.retrySave(id);
      expect(db.get('items', id)!['status'], 'success');
      final download = await seedItem('downloadFailed');
      await c.retryDownload(download);
      expect(provider.downloads, 1);
      expect(db.get('images', download), isNotNull);
      expect(provider.calls.length, 1);
    },
  );
  test('prompt and references validated before enqueue; missing files leave draft intact', () async {
    await c.setPrompt(' \n ');
    await expectLater(c.submit(), code('prompt'));
    await c.setPrompt('😀' * 16001);
    await expectLater(c.submit(), code('prompt'));
    await c.setPrompt('ok');
    final file = media.resolve('references/ref.png');
    await file.parent.create();
    await file.writeAsBytes([42]);
    final ref = {
      'path': 'references/ref.png',
      'mime': 'image/png',
      'width': 1,
      'height': 1,
    };
    await expectLater(
      c.useReference({...ref, 'mime': 'image/avif'}),
      code('format'),
    );
    for (var i = 0; i < 4; i++) {
      await c.useReference(ref);
    }
    await expectLater(c.useReference(ref), code('refLimit'));
    await file.delete();
    await expectLater(c.submit(), code('missingFile'));
    expect(c.references.length, 4);
    expect(c.prompt, 'ok');
    expect(c.history, isEmpty);
    expect(provider.calls, isEmpty);
  });
}
