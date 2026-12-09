// Standalone debug entrypoint; launched twice by tool/verify_interruption.ps1.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_mobile/core/generation_service.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/controller.dart';

const background = bool.fromEnvironment('IRIS_BACKGROUND_RUN');
const run = String.fromEnvironment('IRIS_INTERRUPTION_RUN');
const package = 'com.example.iris_mobile.qa.r$run';
const prompt = 'Synthetic interruption probe';
const fixtureKey = 'mock-interruption-only';

void check(bool ok, String reason) {
  if (!ok) throw StateError(reason);
}

void main() {
  if (!kDebugMode ||
      !Platform.isAndroid ||
      !RegExp(r'^[a-f0-9]{32}$').hasMatch(run)) {
    return;
  }
  final process = utf8
      .decode(File('/proc/self/cmdline').readAsBytesSync())
      .split('\x00')
      .first;
  // Fail closed even if the APK was mispackaged.
  if (process != package) return;
  final root = Directory('/data/data/$package/files/probe-$run');
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      runApp(const SizedBox.shrink());
      await probe(root);
    },
    (error, _) {
      if (root.existsSync()) {
        File('${root.path}/failed').writeAsStringSync(
          error is StateError ? error.message : '${error.runtimeType}',
          flush: true,
        );
      }
    },
  );
}

Future<void> probe(Directory root) async {
  File marker(String name) => File('${root.path}/$name');
  final restart = root.existsSync();
  if (!restart) root.createSync(recursive: true);
  final ready = marker('ready'), posts = marker('posts'), port = marker('port');
  if (restart) {
    check(
      ready.existsSync() &&
          posts.readAsStringSync() == 'P' &&
          !marker('failed').existsSync() &&
          !marker('pass').existsSync(),
      'invalid restart',
    );
  }
  // Rebind the *same* endpoint before recovery, so a replay cannot go unnoticed
  // merely because the first process took its mock server down with it.
  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    restart ? int.parse(port.readAsStringSync()) : 0,
  );
  if (!restart) port.writeAsStringSync('${server.port}', flush: true);
  final base = 'http://127.0.0.1:${server.port}/$run';
  final store = await IrisStore.open(root);
  final providers = ProviderService(store, allowLoopbackHttp: true);
  final media = MediaLibrary(store, root);
  final studio = StudioController(
    store,
    providers,
    media,
    protectGeneration: protectAndroidGeneration,
  );
  if (background && !restart) {
    await backgroundProbe(root, server, store, providers, studio);
    return;
  }
  server.listen((req) async {
    posts.writeAsStringSync('P', mode: FileMode.append, flush: true);
    check(!restart && posts.readAsStringSync() == 'P', 'extra request');
    check(
      req.method == 'POST' &&
          req.uri.path == '/$run/images/generations' &&
          req.headers.value('authorization') == 'Bearer $fixtureKey',
      'unexpected request',
    );
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    final item = store.all('items').single;
    check(
      body['prompt'] == prompt &&
          body['model'] == 'fixture' &&
          item['status'] == 'sending',
      'not the fixture attempt',
    );
    ready.writeAsStringSync('${item['id']}:${item['attemptId']}', flush: true);
    // Intentionally leave req.response open until Android kills this process.
  });

  if (!restart) {
    await providers.save(
      name: 'Fixture',
      baseUrl: base,
      models: ['fixture'],
      apiKey: fixtureKey,
    );
    await media.recover();
    await studio.initialize();
    await studio.setPrompt(prompt);
    await studio.submit();
    return;
  }
  check(
    providers.entries.single.baseUrl == base &&
        providers.entries.single.hasApiKey,
    'wrong fixture provider',
  );
  final before = store.all('items').single;
  final id = before['id'] as String, session = before['sessionId'] as String;
  check(
    before['status'] == 'sending' &&
        before['attemptId'] is String &&
        ready.readAsStringSync() == '$id:${before['attemptId']}',
    'missing durable sending claim',
  );
  var requeued = false;
  store.addListener(() {
    final row = store.get('items', id);
    if (row?['status'] == 'queued' ||
        row?['attemptId'] != before['attemptId']) {
      requeued = true;
    }
  });
  await media.recover();
  await studio.initialize();
  await studio.openSession(session);
  void verify() {
    final row = studio.items(studio.batches.single['id']).single;
    check(
      row['id'] == id &&
          row['status'] == 'uncertain' &&
          row['error'] == 'interrupted' &&
          !studio.busy(session) &&
          !requeued &&
          store.all('items').length == 1 &&
          store.all('images').isEmpty &&
          posts.readAsStringSync() == 'P',
      'replay or incorrect recovery',
    );
  }

  verify();
  await Future<void>.delayed(const Duration(seconds: 5));
  verify();
  marker('pass').writeAsStringSync(run, flush: true);
}

Future<void> backgroundProbe(
  Directory root,
  HttpServer server,
  IrisStore store,
  ProviderService providers,
  StudioController studio,
) async {
  File marker(String name) => File('${root.path}/$name');
  Future<void> waitFor(bool Function() condition) async {
    final deadline = Stopwatch()..start();
    while (!condition()) {
      check(deadline.elapsed < const Duration(seconds: 45), 'timed out');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  int posts = 0;
  server.listen((req) async {
    final index = ++posts;
    check(index <= 2, 'unexpected extra POST');
    check(
      req.method == 'POST' && req.uri.path == '/images/generations',
      'unexpected request',
    );
    await req.drain<void>();
    marker('ready-$index').writeAsStringSync(run, flush: true);
    // The host backgrounds the Activity, then turns off the display, before
    // letting the respective request finish. It won't bring Iris back to finish.
    await waitFor(() => marker('release-$index').existsSync());
    req.response.headers.contentType = ContentType.json;
    req.response.write(
      jsonEncode({
        'data': [
          {
            'b64_json': 'iVBORw0KGgoAAAANSUhEUgAAAAMAAAACCAIAAAASFvFNAAAAFElEQVR4nGPUDdnAAAZMEIqBgQEAFSsBNerphhEAAAAASUVORK5CYII=',
          },
        ],
      }),
    );
    await req.response.close();
  });
  await providers.save(
    name: 'Fixture',
    baseUrl: 'http://127.0.0.1:${server.port}',
    models: ['fixture'],
    apiKey: fixtureKey,
  );
  await studio.initialize();
  await studio.setPrompt(prompt);
  await studio.setSettings({'count': 2});
  await studio.submit();
  await waitFor(() => store.all('images').isNotEmpty);
  marker('saved-1').writeAsStringSync(run, flush: true);
  await waitFor(() => !studio.busy(studio.activeId));
  check(posts == 2 && store.all('images').length == 2, 'images not saved');
  marker('pass').writeAsStringSync(run, flush: true);
  await server.close(force: true);
}
