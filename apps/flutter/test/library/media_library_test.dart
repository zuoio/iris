import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/library/library.dart';

import 'generated_image.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late IrisStore store;
  late MediaLibrary library;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('iris-library-');
    store = await IrisStore.memory();
    library = MediaLibrary(store, Directory('${temp.path}/private'));
  });
  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });
  Future<MediaRecord> save(
    String id, {
    List<MediaRecord> refs = const [],
  }) async {
    final dest = await library.staging(id);
    await dest.writeAsBytes(png(), flush: true);
    return library.saveResult(id, dest, {
      'prompt': 'botanical study',
      'providerName': 'local mock',
      'model': 'test',
      'references': refs,
      'createdAt': 42,
      'path': 'forged',
      'mime': 'image/jpeg',
      'width': 987,
      'secretField': 'not persisted',
    });
  }

  test(
    'publishes once with authoritative media fields and a metadata allowlist',
    () async {
      final row = await save('example01');
      expect(row, containsPair('path', 'images/example01.png'));
      expect(
        [row['id'], row['width'], row['height'], row['mime'], row['createdAt']],
        ['example01', 80, 40, 'image/png', 42],
      );
      expect(row.containsKey('secretField'), false);
      expect(await library.resolve(row['path']).readAsBytes(), png());
      expect(await (await library.staging('example01')).exists(), false);
      await library.favorite('example01', true);
      final replay = await library.saveResult(
        'example01',
        await library.staging('example01'),
        {},
      );
      expect(replay['favorite'], true);
      expect(store.all('images'), hasLength(1));
      expect(store.all('mediaWrites'), isEmpty);
    },
  );
  test(
    'rejects traversal, oversized references and malformed/unsupported images',
    () async {
      for (final p in [
        '../abc',
        'images/../a',
        'images/..\\a',
        '/a',
        'images/',
        'images/a:b',
        'unknown/foo',
      ]) {
        expect(() => library.resolve(p), throwsArgumentError);
      }
      expect(() => library.staging('../bad'), throwsArgumentError);
      final bad = File('${temp.path}/bad.png');
      for (final bytes in [
        [1, 2, 3],
        [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0],
      ]) {
        await bad.writeAsBytes(bytes);
        await expectLater(
          library.importReference(bad),
          throwsA(isA<MediaValidationException>()),
        );
      }
      final large = await bad.open(mode: FileMode.write);
      await large.truncate(MediaLibrary.referenceLimit + 1);
      await large.close();
      await expectLater(
        library.importReference(bad),
        throwsA(isA<MediaValidationException>()),
      );
      expect(await library.usageBytes(), 0);
    },
  );
  test(
    'recovers a validated journal on either side of rename idempotently',
    () async {
      for (final renamed in [true, false]) {
        final id = 'job-$renamed';
        final stage = await library.staging(id);
        await stage.writeAsBytes(png(), flush: true);
        final path = 'images/$id.png';
        await store.put('mediaWrites', id, {
          'id': id,
          'path': path,
          'prompt': 'p',
          'model': 'm',
          'providerId': 'p',
          'providerName': 'p',
          'resolution': '1K',
          'ratio': '2:1',
          'quality': 'auto',
          'size': '80x40',
          'createdAt': 42,
          'width': 80,
          'height': 40,
          'mime': 'image/png',
          'references': [],
          'favorite': false,
        });
        if (renamed) {
          final out = library.resolve(path);
          await out.parent.create(recursive: true);
          await stage.rename(out.path);
        }
      }
      await library.recover();
      await library.recover();
      expect(store.all('images'), hasLength(2));
      expect(store.all('mediaWrites'), isEmpty);
      for (final row in store.all('images')) {
        expect(await library.resolve(row['path']).readAsBytes(), png());
      }
    },
  );
  test('cache and startup cleanup preserve owners and pending stages; orphan deletion is retryable', () async {
    final external = File('${temp.path}/picker.tmp');
    await external.writeAsBytes(png(width: 800, height: 200));
    final imported = await library.importReference(external);
    await external.delete();
    final origin = await save('origin');
    final asRef = await library.artworkReference('origin');
    expect(asRef.keys.toSet(), {'id', 'path', 'width', 'height', 'mime'});
    await store.put('drafts', 'slot', {
      'references': [imported, asRef],
    });
    await save('derived', refs: [asRef]);
    final pending = await library.staging('pending');
    await pending.writeAsBytes(png());
    await store.put('items', 'pending', {'status': 'saveFailed'});
    final orphan = await library.staging('abandoned');
    await orphan.writeAsBytes(png());
    final thumb = await library.thumbnail(imported['path']);
    final bytes = await thumb.readAsBytes();
    final width = ByteData.sublistView(bytes).getUint32(16),
        height = ByteData.sublistView(bytes).getUint32(20);
    expect([width, height], [384, 96]);
    final before = await library.usageBytes();
    await library.clearCache();
    expect(await library.usageBytes(), before - bytes.length);
    expect(await thumb.exists(), false);
    await library.deleteArtworks(['origin']);
    expect(store.get('images', 'origin'), null);
    final original = library.resolve(origin['path']);
    expect(await original.exists(), true);
    final reboot = MediaLibrary(store, library.root);
    await reboot.recover();
    expect(await pending.exists(), true);
    expect(await orphan.exists(), false);
    expect(await reboot.resolve(imported['path']).exists(), true);
    await store.remove('drafts', 'slot');
    await reboot.collectOrphans();
    expect(await reboot.resolve(imported['path']).exists(), false);
    expect(await original.exists(), true);
    // Simulate interruption after the logical delete but before unlink.
    await store.remove('images', 'derived');
    await reboot.recover();
    expect(await original.exists(), false);
    expect(await reboot.resolve('images/derived.png').exists(), false);
    expect(await pending.exists(), true);
  });
  test('exports original bytes with deterministic names; cancellation is not success', () async {
    final row = await save('abcdefgh0123456789');
    final calls = <MethodCall>[];
    const ch = MethodChannel('iris/media');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      return call.method == 'saveToGallery';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(ch, null));
    expect(await library.exportFile(row['id']), false);
    expect(await library.saveToGallery(row['id']), true);
    expect(calls.map((c) => c.method), ['exportFile', 'saveToGallery']);
    for (final call in calls) {
      expect(call.arguments, {
        'path': library.resolve(row['path']).path,
        'name': 'iris-abcdefgh.png',
        'mime': 'image/png',
      });
    }
  });
  test(
    'bad journal and missing file do not prevent boot; preserve local repair',
    () async {
      final row = await save('template');
      final stage = await library.staging('working');
      await stage.writeAsBytes(png());
      await store.put('mediaWrites', 'broken', {'path': 7});
      await store.put('mediaWrites', 'gone', {
        ...row,
        'path': 'images/gone.png',
      });
      await store.put('mediaWrites', 'working', {
        ...row,
        'path': 'images/working.png',
      });
      final salvage = library.resolve('images/broken.png');
      await salvage.writeAsBytes(png());
      await library.recover();
      expect(library.deferredWrites, {'broken', 'gone'});
      expect(store.get('images', 'template'), isNotNull);
      expect(store.get('images', 'working'), isNotNull);
      await expectLater(
        library.saveResult('gone', await library.staging('gone'), {}),
        throwsA(isA<MediaValidationException>()),
      );
      expect(await salvage.exists(), true);
      final repaired = await library.saveResult(
        'broken',
        await library.staging('broken'),
        {'prompt': 'snapshot'},
      );
      expect(repaired['prompt'], 'snapshot');
      expect(store.get('mediaWrites', 'broken'), isNull);
    },
  );
  test(
    'AVIF result preserves original on capable engines; references reject AVIF',
    () async {
      // Generated with Pillow: Image.new('RGB',(12,6),'orange').save(...,format='AVIF').
      final bytes = base64Decode(
        'AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQAAAEAAQAAAAEAAAETAAAALAAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2xvcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAAADAAAAAYAAAAQcGl4aQAAAAADCAgIAAAADGF2MUOBAAwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoMEAAAANG1kYXQSAAoIGAyutEBDQaEyHhTHh4ZlAgggnlAAAADLqtUYYFIixo0/984r7rCPYA==',
      );
      final stage = await library.staging('avif');
      await stage.writeAsBytes(bytes);
      await expectLater(
        library.importReference(stage),
        throwsA(isA<MediaValidationException>()),
      );
      // The desktop test engine's codec set need not match Android/iOS. Never
      // accept the header alone just to make an unsupported engine report success.
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      ui.ImageDescriptor? descriptor;
      ui.Codec? codec;
      var supported = false;
      try {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        codec = await descriptor.instantiateCodec();
        final frame = await codec.getNextFrame();
        frame.image.dispose();
        supported = true;
      } on Exception {
        supported = false;
      } finally {
        codec?.dispose();
        descriptor?.dispose();
        buffer.dispose();
      }
      if (supported) {
        final row = await library.saveResult('avif', stage, {});
        expect(
          [row['path'], row['mime'], row['width'], row['height']],
          ['images/avif.avif', 'image/avif', 12, 6],
        );
        expect(await library.resolve(row['path']).readAsBytes(), bytes);
        expect(
          await (await library.thumbnail(row['path'])).length(),
          greaterThan(0),
        );
        await expectLater(
          library.artworkReference('avif'),
          throwsA(isA<MediaValidationException>()),
        );
      } else {
        await expectLater(
          library.saveResult('avif', stage, {}),
          throwsA(
            isA<MediaValidationException>().having(
              (e) => e.en,
              'decode failure',
              contains('decoded'),
            ),
          ),
        );
        expect(store.get('images', 'avif'), isNull);
      }
      await stage.writeAsBytes(bytes.sublist(0, 32));
      await expectLater(
        library.saveResult('invalid-result', stage, {}),
        throwsA(isA<MediaValidationException>()),
      );
      expect(store.get('mediaWrites', 'invalid-result'), isNull);
      expect(store.get('images', 'invalid-result'), isNull);
    },
  );
}
