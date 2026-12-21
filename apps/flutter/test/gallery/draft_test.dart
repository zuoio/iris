import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/gallery/catalog.dart';
import 'package:iris_mobile/gallery/repository.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late Directory root;
  late IrisStore store;
  late StudioController studio;
  late HttpServer server;
  late GalleryItem pose, person;
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4r8TwHwAFZgIhV6ypwQAAAABJRU5ErkJggg==',
  );
  Future<void> boot() async {
    store = await IrisStore.open(root);
    final media = MediaLibrary(store, root);
    await media.recover();
    studio = StudioController(
      store,
      ProviderService(store),
      media,
      gallery: GalleryRepository(
        media,
        allowLoopbackHttp: true,
        loadCatalog: () async => GalleryCatalog([pose, person]),
      ),
    );
    await studio.initialize();
  }

  Future<void> restart() async {
    studio.dispose();
    await store.close();
    await boot();
  }

  Future<void> settle() async {
    for (var i = 0; i < 200; i++) {
      if (!studio.references.any((r) => studio.preparing(r['id']))) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('Gallery preparation timed out');
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('iris-gallery-');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    GalleryItem entry(String kind) => GalleryItem({
      'id': kind,
      'category': kind,
      'name': kind,
      'description': '',
      'originalUrl': 'http://127.0.0.1:${server.port}/$kind',
      'hash': sha256.convert(bytes).toString(),
      'size': bytes.length,
    });
    pose = entry('pose');
    person = entry('person');
    await boot();
  });
  tearDown(() async {
    await server.close(force: true);
    studio.dispose();
    await store.close();
    await root.delete(recursive: true);
  });
  test(
    'selection and group favorites survive restart independently of drafts',
    () async {
      final repo = studio.gallery;
      await repo.remember(person.kind, person);
      await repo.remember(pose.kind, pose);
      await repo.favorite(pose, true);
      await restart();
      final index = await studio.gallery.catalog();
      expect(studio.gallery.selection(index), {
        person.kind: person,
        pose.kind: pose,
      });
      expect(studio.gallery.favorites, {pose.favoriteKey});
      expect(studio.gallery.selection(GalleryCatalog([])), isEmpty);
      await studio.gallery.remember(person.kind, null);
      await studio.gallery.favorite(pose, false);
      await restart();
      expect(studio.gallery.selection(index), {pose.kind: pose});
      expect(studio.gallery.favorites, isEmpty);
    },
  );
  test('gallery picker survives restart; removal preserves references, never replaces an existing draft silently', () async {
    await studio.setPrompt('keep');
    final file = await File('${root.path}/photo.png').writeAsBytes(bytes);
    final token = await studio.beginGalleryPicker(
      MaterialKind.person,
      '',
      'local',
    );
    await restart();
    await studio.finishPicker(token, [file]);
    final item = studio.gallery.uploads.single;
    expect(item.name, 'photo');
    expect(studio.references, isEmpty);
    await studio.gallery.edit(item.id, 'new', 'person');
    expect(studio.gallery.uploads.single.name, 'new');
    final selected = {MaterialKind.person: item};
    await expectLater(
      studio.startGallery(selected, 'new', null),
      throwsA(isA<StudioError>()),
    );
    expect(studio.prompt, 'keep');
    await studio.startGallery(selected, 'new', null, replace: true);
    final original = studio.library.resolve(studio.references.single['path']);
    await studio.gallery.favorite(item, true);
    await studio.gallery.remember(item.kind, item);
    await studio.gallery.remove(item.id);
    expect(studio.gallery.favorites, isEmpty);
    expect(store.all('gallerySelection'), isEmpty);
    await restart();
    expect(studio.gallery.uploads, isEmpty);
    expect(await original.exists(), isTrue);
    await studio.removeRef(0);
    expect(await original.exists(), isFalse);
  });
  test(
    'a late download updates only its original draft across session switches',
    () async {
      final incoming = Completer<HttpRequest>();
      server.listen(incoming.complete);
      await store.put('sessions', 'history', {
        'title': 'History',
        'updatedAt': 1,
      });
      await studio.openSession('history');
      await studio.setPrompt('historical draft');
      await studio.startGallery({MaterialKind.pose: pose}, 'new draft', null);
      final token = studio.references.single['id'];
      final request = await incoming.future.timeout(const Duration(seconds: 3));
      await studio.openSession('history');
      request.response.add(bytes);
      await request.response.close();
      for (var i = 0; i < 200 && studio.preparing(token); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(studio.prompt, 'historical draft');
      expect(studio.references, isEmpty);
      await studio.openSession(null);
      expect(studio.prompt, 'new draft');
      expect(studio.references.single['mime'], 'image/png');
      expect(store.all('items'), isEmpty);
    },
  );
  test(
    'a failed reference stays individually removable and clears the notice',
    () async {
      server.listen((request) {
        request.response.statusCode = 404;
        request.response.close();
      });
      await studio.startGallery({MaterialKind.pose: pose}, 'edit', null);
      await settle();
      expect(studio.notice, 'preparing');
      await studio.removeRef(0);
      expect(studio.hasPendingGallery, isFalse);
      expect(studio.notice, isNull);
      expect(studio.prompt, 'edit');
    },
  );
  test(
    'reordering pending and ready references preserves slots and prompt',
    () async {
      final release = Completer<void>();
      server.listen((request) async {
        await release.future;
        request.response.add(bytes);
        await request.response.close();
      });
      await studio.startGallery(
        {pose.kind: pose, person.kind: person},
        r'$person.image $pose.image',
        null,
      );
      final slots = studio.references.map((r) => r['id']).toList();
      await studio.moveRef(0, 1);
      expect(studio.references.first['galleryId'], pose.id);
      release.complete();
      await settle();
      expect(studio.references.map((r) => r['gallerySlot']), slots.reversed);
      await restart();
      expect(studio.references.map((r) => r['gallerySlot']), slots.reversed);
      expect(studio.prompt, '图1 图2');
      await studio.moveRef(1, 0);
      expect(studio.references.map((r) => r['gallerySlot']), slots);
      expect(studio.prompt, '图1 图2');
      expect(store.all('batches'), isEmpty);
    },
  );
  test('parallel GETs respect removal, edits, hash failure, restart, retry and cache ownership', () async {
    final requests = <HttpRequest>[];
    final started = Completer<void>();
    server.listen((r) {
      requests.add(r);
      if (requests.length == 2) started.complete();
      if (requests.length > 2) {
        r.response.add(bytes);
        r.response.close();
      }
    });
    await studio.startGallery(
      {MaterialKind.pose: pose, MaterialKind.person: person},
      r'$pose.image $person.image',
      null,
    );
    expect(studio.prompt, '图2 图1');
    await started.future.timeout(const Duration(seconds: 3));
    await expectLater(
      studio.submit(),
      throwsA(isA<StudioError>().having((e) => e.code, 'code', 'preparing')),
    );
    final removed = studio.references.first['id'];
    await studio.removeRef(0);
    await studio.setPrompt('edited');
    for (final r in requests) {
      expect(r.method, 'GET');
      expect(r.headers.value('authorization'), isNull);
      r.response.add(r.uri.path == '/pose' ? bytes.reversed.toList() : bytes);
      await r.response.close();
    }
    await settle();
    while (studio.preparing(removed)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(studio.references.single['galleryId'], 'pose');
    expect(studio.prompt, 'edited');
    await studio.library.clearCache();
    await restart();
    expect(studio.hasPendingGallery, isTrue);
    expect(requests.length, 2);
    await studio.prepareGallery(studio.references.single);
    expect(studio.hasPendingGallery, isFalse);
    expect(requests.length, 3);
    final path = studio.references.single['path'];
    await studio.startGallery(
      {MaterialKind.pose: pose},
      'second',
      null,
      replace: true,
    );
    await settle();
    expect(studio.references.single['path'], path);
    expect(requests.length, 3);
    await studio.library.clearCache();
    expect(await studio.library.resolve(path).exists(), isTrue);
    expect(store.all('batches'), isEmpty);
  });
}
