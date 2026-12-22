import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:iris_mobile/core/preferences.dart';
import 'package:iris_mobile/core/runtime.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/gallery/catalog.dart';
import 'package:iris_mobile/gallery/repository.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/main.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

Future<List<int>> _makePng() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xffb35437), ui.BlendMode.src);
  final picture = recorder.endRecording(),
      image = await picture.toImage(3840, 2160);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'device: direct Images requests, 4K batch, edit, secure storage and offline restart',
    (tester) async {
      final initialRss = ProcessInfo.currentRss;
      final png = await _makePng();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final base = 'http://127.0.0.1:${server.port}/gateway/v1';
      final events = <Map<String, dynamic>>[];
      final failures = <Object>[];
      const fake = 'iris-integration-fixture-not-a-credential';
      final allDispatched = Completer<void>();
      var active = 0, peak = 0;
      server.listen((req) async {
        active++;
        if (active > peak) peak = active;
        try {
          final body = await req.fold<List<int>>([], (l, b) => l..addAll(b));
          final auth = req.headers.value('authorization');
          events.add({
            'path': req.uri.path,
            'method': req.method,
            'auth': auth,
            'body': body,
          });
          if (req.uri.path.endsWith('/images/generations')) {
            // No request may depend on a prior response when all four have quota.
            if (events.length == 4) allDispatched.complete();
            await allDispatched.future.timeout(const Duration(seconds: 15));
            req.response.headers.contentType = ContentType('image', 'png');
            req.response.add(png);
          } else if (req.uri.path.endsWith('/images/edits')) {
            req.response.headers.contentType = ContentType.json;
            req.response.write(
              jsonEncode({
                'data': [
                  {'url': 'http://127.0.0.1:${server.port}/asset.png'},
                ],
              }),
            );
          } else if (req.uri.path == '/asset.png') {
            req.response.headers.contentType = ContentType('image', 'png');
            req.response.add(png);
          } else {
            req.response.statusCode = 404;
          }
          await req.response.close();
        } catch (e) {
          failures.add(e);
        } finally {
          active--;
        }
      });
      final root = await Directory(
        '${(await getApplicationSupportDirectory()).path}/iris-qa',
      ).create(recursive: true).then((dir) => dir.createTemp('run-'));
      var store = await IrisStore.open(root);
      var providers = ProviderService(store, allowLoopbackHttp: true);
      var library = MediaLibrary(store, root);
      var studio = StudioController(store, providers, library);
      final prefs = await AppPreferences.load(),
          oldMode = prefs.mode,
          oldLanguage = prefs.language;
      await prefs.setLanguage('en');
      String? ownedProvider;
      try {
        await library.recover();
        await studio.initialize();
        // Android packaging must preserve the catalog key and compressed bytes.
        expect((await GalleryCatalog.load()).byId, isNotEmpty);
        final provider = await providers.save(
          name: 'Local integration fixture',
          baseUrl: base,
          models: ['fixture'],
          apiKey: fake,
          rpm: 10,
        );
        ownedProvider = provider.id;
        expect(
          jsonEncode([for (final b in store.buckets) store.all(b)]),
          isNot(contains(fake)),
        );
        await studio.setSettings({
          'resolution': '4k',
          'ratio': '16:9',
          'count': 4,
        });
        final r = IrisRuntime(store, prefs, providers, library, studio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [runtimeProvider.overrideWith((_) async => r)],
            child: const IrisApp(),
          ),
        );
        await tester.pumpAndSettle();
        final prompt = find.byType(TextField).first;
        await tester.ensureVisible(prompt);
        await tester.enterText(prompt, 'device mock batch');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final send = find.byTooltip('Generate 4');
        await tester.ensureVisible(send);
        await tester.tap(send);
        Future<void> until(bool Function() done) async {
          final limit = DateTime.now().add(const Duration(seconds: 55));
          while (!done() && DateTime.now().isBefore(limit)) {
            await tester.pump(const Duration(milliseconds: 100));
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          expect(
            done(),
            isTrue,
            reason:
                'States: ${store.all('items').map((i) => [i['status'], i['error']]).toList()}',
          );
        }

        await until(
          () =>
              store.all('images').length == 4 && !studio.busy(studio.activeId),
        );
        final posts = events.where((e) => e['method'] == 'POST').toList();
        expect(posts, hasLength(4));
        expect(peak, 4);
        for (final e in posts) {
          final obj = jsonDecode(utf8.decode(e['body'] as List<int>));
          expect(obj['size'], '3840x2160');
          expect(obj.containsKey('quality'), false);
          expect(obj.containsKey('n'), false);
          expect(e['auth'], 'Bearer $fake');
        }
        final first = store.all('images').first;
        expect(first['width'], 3840);
        expect(first['height'], 2160);
        await library.favorite(first['id'], true);
        await studio.useReference(await library.artworkReference(first['id']));
        await studio.setSettings({'count': 1});
        await studio.setPrompt('device mock edit', refreshText: true);
        await studio.submit();
        await until(
          () =>
              store.all('images').length == 5 && !studio.busy(studio.activeId),
        );
        final edit = events.singleWhere(
          (e) => e['path'] == '/gateway/v1/images/edits',
        );
        expect(edit['auth'], 'Bearer $fake');
        expect(
          latin1.decode(edit['body'] as List<int>),
          contains('name="image[]"'),
        );
        expect(
          events.singleWhere((e) => e['path'] == '/asset.png')['auth'],
          isNull,
        );
        final sessionId = studio.activeId;
        final sidebar = find.byKey(const ValueKey('sidebar-open'));
        final navLibrary = find.byKey(const ValueKey('nav-library'));
        expect(navLibrary, findsNothing);
        await tester.tap(sidebar);
        await tester.pumpAndSettle();
        await tester.tap(navLibrary);
        await tester.pumpAndSettle();
        expect(find.byType(LibraryPage), findsOneWidget);
        expect(navLibrary, findsNothing);
        final ref = studioRefs(
          store.all('batches').lastWhere((b) => studioRefs(b).isNotEmpty),
        ).single;
        final other = store
            .all('images')
            .firstWhere((e) => e['id'] != first['id']);
        if (const bool.fromEnvironment('IRIS_TEST_GALLERY')) {
          expect(await library.saveToGallery(other['id']), isTrue);
        }
        await library.deleteArtworks([first['id']]);
        expect(await library.resolve(ref['path']).exists(), true);
        await library.clearCache();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        studio.dispose();
        await store.close();
        await server.close(force: true);
        store = await IrisStore.open(root);
        providers = ProviderService(store, allowLoopbackHttp: true);
        library = MediaLibrary(store, root);
        // Only render synthetic images on device.
        studio = StudioController(
          store,
          providers,
          library,
          gallery: GalleryRepository(
            library,
            loadCatalog: () async => GalleryCatalog([]),
          ),
        );
        await library.recover();
        await studio.initialize();
        expect(studio.history, hasLength(1));
        expect(studio.batches, isEmpty);
        final offline = IrisRuntime(store, prefs, providers, library, studio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [runtimeProvider.overrideWith((_) async => offline)],
            child: const IrisApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(studio.activeId, isNot(sessionId));
        await tester.tap(sidebar);
        await tester.pumpAndSettle();
        final history = find.byKey(ValueKey('history-$sessionId'));
        await tester.ensureVisible(history);
        await tester.tap(history);
        await tester.pumpAndSettle();
        expect(history, findsNothing);
        expect(find.byKey(const ValueKey('studio-prompt')), findsOneWidget);
        expect(studio.activeId, sessionId);
        expect(studio.batches.map((batch) => batch['prompt']), [
          'device mock batch',
          'device mock edit',
        ]);
        expect(store.all('images'), hasLength(4));
        expect(await library.resolve(other['path']).length(), png.length);
        expect(await library.resolve(ref['path']).exists(), true);
        // Same synthetic AVIF as the protocol test. Exercise the actual Android decoder.
        final avif = await library.staging('device-avif');
        await avif.writeAsBytes(
          base64Decode(
            'AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQAAAEAAQAAAAEAAAETAAAAKQAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2xvcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAAAAwAAAAIAAAAQcGl4aQAAAAADCAgIAAAADGF2MUOBAAwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoMEAAAAMW1kYXQSAAoIGAQrRAQ0GhAyGxTHh4ZlAgggnlAAAABIWtlc1jHEfIpRJVZreA==',
          ),
        );
        final decoded = await library.saveResult('device-avif', avif, {
          'prompt': 'codec fixture',
        });
        expect(decoded['mime'], 'image/avif');
        expect(
          await library.resolve(decoded['path']).readAsBytes(),
          base64Decode(
            'AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQAAAEAAQAAAAEAAAETAAAAKQAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2xvcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAAAAwAAAAIAAAAQcGl4aQAAAAADCAgIAAAADGF2MUOBAAwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoMEAAAAMW1kYXQSAAoIGAQrRAQ0GhAyGxTHh4ZlAgggnlAAAABIWtlc1jHEfIpRJVZreA==',
          ),
        );
        final picker = await studio.beginGalleryPicker(
          MaterialKind.person,
          'Fixture',
          '',
        );
        await studio.finishPicker(picker, [library.resolve(other['path'])]);
        await tester.tap(sidebar);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('nav-gallery')));
        await tester.pumpAndSettle();
        expect(find.text('Fixture'), findsNothing);
        final cover = find.byKey(ValueKey(studio.gallery.uploads.single.id));
        await tester.tap(cover);
        await tester.pumpAndSettle();
        expect(find.text('Fixture'), findsOneWidget);
        expect(find.byTooltip('Delete material'), findsOneWidget);
        await tester.tap(find.byTooltip('Edit material'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        await tester.enterText(
          find.byType(TextFormField).first,
          'Updated fixture',
        );
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        await until(
          () => studio.gallery.uploads.single.name == 'Updated fixture',
        );
        expect(studio.references, isEmpty);
        await tester.tap(find.byTooltip('Add to favorites'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Select'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        await until(() => studio.references.isNotEmpty);
        expect(studio.prompt, contains('图1'));
        expect(studio.activeId, isNot(sessionId));
        await tester.tap(sidebar);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('nav-gallery')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Favorites'));
        await tester.pumpAndSettle();
        expect(find.text('Selected'), findsOneWidget);
        expect(find.byTooltip('Remove from favorites'), findsOneWidget);
        expect(store.all('batches'), hasLength(2));
        expect(events, hasLength(6));
        expect(failures, isEmpty);
        // Counts and sizes only: no URL, credentials, prompt or image content in output.
        debugPrint(
          'IRIS_DEVICE_QA: byteLength=${png.length}, batch=4, width=3840, height=2160, peakRequests=$peak, posts=5, anonymousDownloads=1, initialRss=$initialRss, processMaxRss=${ProcessInfo.maxRss}',
        );
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        if (ownedProvider != null &&
            providers.entries.any((e) => e.id == ownedProvider)) {
          await providers.remove(ownedProvider);
        }
        await prefs.setAppearance(oldMode);
        await prefs.setLanguage(oldLanguage);
        prefs.dispose();
        studio.dispose();
        await store.close();
        await server.close(force: true);
        await root.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
