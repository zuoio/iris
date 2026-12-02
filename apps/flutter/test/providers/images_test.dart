import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/providers/providers.dart';

import 'configuration_test.dart' show MemoryVault, failure;

void main() {
  late HttpServer server;
  late String base;
  late IrisStore store;
  late ProviderService service;
  late MemoryVault vault;
  late ProviderConfig p;
  late Directory tmp;
  late File dest;
  late List<int> png;
  late Future<void> Function(HttpRequest r) handle;
  late List<String> hits;
  Future<void> reply(HttpRequest r, Object json) async {
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode(json));
    await r.response.close();
  }

  setUp(() async {
    store = await IrisStore.memory();
    vault = MemoryVault();
    service = ProviderService(store, vault: vault, allowLoopbackHttp: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    hits = [];
    server.listen((r) async {
      hits.add('${r.method} ${r.uri.path}');
      await handle(r);
    });
    p = await service.save(
      name: 'Mock',
      baseUrl: '$base/prefix/v1/images/edits',
      models: ['raw-a'],
      labels: {'raw-a': 'Pretty'},
      apiKey: 'bearer mock-only',
    );
    tmp = await Directory.systemTemp.createTemp('iris-provider-test-');
    dest = File('${tmp.path}/item.staging');
    png = await File('test/providers/fixtures/tile.png').readAsBytes();
  });
  tearDown(() async {
    await server.close(force: true);
    await store.close();
    await tmp.delete(recursive: true);
  });
  Future<File> generate({
    List<File> refs = const [],
    String quality = 'auto',
    String? field,
  }) => service.generate(
    providerId: p.id,
    expectedBaseUrl: p.baseUrl,
    model: 'raw-a',
    prompt: 'a mock tile',
    size: '1024x1024',
    quality: quality,
    references: refs,
    editField: field,
    destination: dest,
  );
  test('text JSON uses raw ID and exactly one bearer; base64 and data URL preserve original', () async {
    final bodies = <Object?>[], auth = <String?>[];
    var prefix = '';
    handle = (r) async {
      auth.add(r.headers.value('authorization'));
      bodies.add(jsonDecode(await utf8.decoder.bind(r).join()));
      await reply(r, {
        'data': [
          {'b64_json': '$prefix${base64Encode(png)}'},
        ],
      });
    };
    expect(p.labelFor('raw-a'), 'Pretty');
    expect(await (await generate()).readAsBytes(), png);
    prefix = 'data:image/png;base64,';
    expect(await (await generate(quality: 'high')).readAsBytes(), png);
    expect(hits, [
      'POST /prefix/v1/images/generations',
      'POST /prefix/v1/images/generations',
    ]);
    final body = {
      'model': 'raw-a',
      'prompt': 'a mock tile',
      'size': '1024x1024',
    };
    expect(bodies, [
      body,
      {...body, 'quality': 'high'},
    ]);
    expect(auth, ['bearer mock-only', 'bearer mock-only']);
  });
  test('multipart streams refs, uses default and historical field, omits quality=auto and n', () async {
    final bodies = <String>[];
    handle = (r) async {
      bodies.add(await latin1.decoder.bind(r).join());
      r.response.headers.contentType = ContentType('image', 'png');
      r.response.add(png);
      await r.response.close();
    };
    final ref = File('${tmp.path}/private-user-filename');
    await ref.writeAsBytes(png);
    await generate(refs: [ref, ref]);
    await generate(refs: [ref], field: 'reference', quality: 'low');
    expect(hits, everyElement('POST /prefix/v1/images/edits'));
    expect(RegExp('name="image\\[\\]"').allMatches(bodies[0]).length, 2);
    expect(bodies[0], contains(latin1.decode(png)));
    expect(bodies[0], isNot(contains('private-user-filename')));
    expect(bodies[0], isNot(contains('name="quality"')));
    expect(bodies[0], isNot(contains('name="n"')));
    expect(bodies[1], contains('name="reference"'));
    expect(bodies[1], contains('name="quality"\r\n\r\nlow'));
    await expectLater(
      generate(refs: List.filled(5, ref)),
      failure('reference'),
    );
    expect(hits.length, 2);
  });
  test(
    'result GETs and redirect hops have no credentials; retry is GET only',
    () async {
      bool failed = false;
      final headers = <List<String?>>[];
      final cdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => cdn.close(force: true));
      cdn.listen((r) async {
        headers.add([
          r.headers.value('authorization'),
          r.headers.value('cookie'),
          r.headers.value('referer'),
        ]);
        if (!failed) {
          r.response.statusCode = 503;
          failed = true;
        } else {
          r.response.add(png);
        }
        await r.response.close();
      });
      handle = (r) async {
        if (r.method == 'POST') {
          await r.drain<void>();
          r.response.cookies.add(Cookie('mock', 'only'));
          await reply(r, {
            'data': [
              {'url': '$base/result?signature=mock-only'},
            ],
          });
        } else {
          headers.add([
            r.headers.value('authorization'),
            r.headers.value('cookie'),
            r.headers.value('referer'),
          ]);
          r.response.statusCode = 302;
          r.response.headers.set(
            'location',
            'http://127.0.0.1:${cdn.port}/image',
          );
          await r.response.close();
        }
      };
      DownloadRetry? token;
      try {
        await generate();
        fail('expected failure');
      } on GenerationFailure catch (e) {
        expect(e.code, 'downloadFailed');
        expect(e.toString(), isNot(contains('signature')));
        token = e.download;
      }
      expect(token, isNotNull);
      expect(service.canRetryDownload(dest), true);
      expect(await dest.exists(), false);
      expect(
        await (await service.retryDownload(
          token!,
          destination: dest,
        )).readAsBytes(),
        png,
      );
      expect(service.canRetryDownload(dest), false);
      expect(hits, [
        'POST /prefix/v1/images/generations',
        'GET /result',
        'GET /result',
      ]);
      expect(headers.length, 4);
      expect(headers, everyElement([null, null, null]));
    },
  );
  test(
    'expired link cannot be retried; POST redirects never followed',
    () async {
      handle = (r) async {
        await r.drain<void>();
        if (r.method == 'POST') {
          await reply(r, {
            'data': [
              {'url': '$base/gone'},
            ],
          });
        } else {
          r.response.statusCode = 410;
          await r.response.close();
        }
      };
      await expectLater(generate(), failure('downloadExpired'));
      expect(service.canRetryDownload(dest), false);
      handle = (r) async {
        await r.drain<void>();
        r.response.statusCode = 307;
        r.response.headers.set('location', '$base/leak');
        await r.response.close();
      };
      await expectLater(generate(), failure('upstreamEndpoint'));
      expect(hits, isNot(contains('POST /leak')));
    },
  );
  for (final ext in ['png', 'jpg', 'webp', 'gif', 'avif']) {
    test('original bytes preserved: $ext', () async {
      final data = await File('test/providers/fixtures/tile.$ext')
          .readAsBytes();
      handle = (r) async {
        await r.drain<void>();
        r.response.headers.contentType = ContentType('image', 'unknown');
        r.response.add(data);
        await r.response.close();
      };
      // Some host engines lack AVIF. On those builds report unsupported data,
      // not a false success; platform decoder coverage belongs to device tests.
      if (ext == 'avif') {
        bool readable = true;
        try {
          final c = await ui.instantiateImageCodec(data);
          final frame = await c.getNextFrame();
          frame.image.dispose();
          c.dispose();
        } catch (_) {
          readable = false;
        }
        if (!readable) {
          await expectLater(generate(), failure('invalidImage'));
          markTestSkipped('Host cannot decode AVIF; safe rejection verified.');
          return;
        }
      }
      expect(await (await generate()).readAsBytes(), data);
    });
  }
  test('failure details include actual status and redacted response, even on HTTP 200', () async {
    for (final status in [400, 200]) {
      handle = (r) async {
        await r.drain<void>();
        r.response.statusCode = status;
        await reply(r, {
          'error': {
            'param': 'size',
            'message': 'unsupported aspect ratio; mock-only',
            'token': 'private-value',
            'help': 'https://example.invalid/a?signed=private',
          },
        });
      };
      await expectLater(
        generate(),
        throwsA(
          isA<GenerationFailure>()
              .having((e) => e.diagnostic?.status, 'HTTP status', status)
              .having(
                (e) => e.diagnostic?.text,
                'redacted response',
                allOf(
                  contains('unsupported aspect ratio'),
                  contains('size'),
                  isNot(contains('private')),
                  isNot(contains('mock-only')),
                ),
              ),
        ),
      );
    }
  });
  test(
    'plain gateway responses are bounded and empty errors retain HTTP status',
    () async {
      for (final body in ['', 'gateway failure\n${'word ' * 2000}']) {
        handle = (r) async {
          await r.drain<void>();
          r.response.statusCode = 502;
          r.response.write(body);
          await r.response.close();
        };
        await expectLater(
          generate(),
          throwsA(
            isA<GenerationFailure>()
                .having((e) => e.diagnostic?.status, 'status', 502)
                .having(
                  (e) => e.diagnostic?.truncated,
                  'truncated',
                  body.isNotEmpty,
                )
                .having(
                  (e) => e.diagnostic?.text,
                  'text',
                  body.isEmpty ? isEmpty : startsWith('gateway failure\n'),
                ),
          ),
        );
      }
    },
  );
  test(
    'refused connection has transport details, not an HTTP response',
    () async {
      await server.close(force: true);
      await expectLater(
        generate(),
        throwsA(
          isA<GenerationFailure>()
              .having((e) => e.code, 'code', 'network')
              .having((e) => e.diagnostic?.status, 'status', isNull)
              .having(
                (e) => e.diagnostic?.text,
                'cause',
                contains('SocketException'),
              ),
        ),
      );
    },
  );
  test('bounded corrupt/error responses preserve previous staging and do not leak input', () async {
    await dest.writeAsBytes(png);
    for (final (status, code, uncertain) in [
      (400, 'upstreamRejected', false),
      (401, 'upstreamAuth', false),
      (404, 'upstreamEndpoint', false),
      (429, 'upstreamRateLimit', false),
      (503, 'upstreamError', true),
      (504, 'upstreamTimeout', true),
    ]) {
      handle = (r) async {
        await r.drain<void>();
        r.response.statusCode = status;
        await reply(r, {'error': 'mock credential and prompt must not escape'});
      };
      await expectLater(generate(), failure(code, uncertain: uncertain));
    }
    for (final (body, code) in [
      ({'data': []}, 'noImage'),
      (
        {
          'data': [
            {'b64_json': '!!!'},
          ],
        },
        'invalidImage',
      ),
      (
        {
          'data': [
            {'url': 'file:///result'},
          ],
        },
        'downloadUrl',
      ),
    ]) {
      handle = (r) async {
        await r.drain<void>();
        await reply(r, body);
      };
      await expectLater(generate(), failure(code));
    }
    handle = (r) async {
      await r.drain<void>();
      r.response.headers.contentType = ContentType('image', 'png');
      r.response.add(png.sublist(0, 12));
      await r.response.close();
    };
    await expectLater(generate(), failure('invalidImage'));
    handle = (r) async {
      await r.drain<void>();
      r.response.headers.contentType = ContentType('image', 'png');
      r.response.contentLength = 34 * 1024 * 1024;
      final s = await r.response.detachSocket();
      s.destroy();
    };
    await expectLater(generate(), failure('responseLimit'));
    expect(await dest.readAsBytes(), png);
    expect(await tmp.list().length, 1);
  });
  test('deadline covers a trickle body and never replays POST', () async {
    await service.save(
      id: p.id,
      name: p.name,
      models: p.models,
      baseUrl: p.baseUrl,
      timeoutSeconds: 1,
    );
    final finished = Completer<void>();
    handle = (r) async {
      await r.drain<void>();
      try {
        r.response.headers.contentType = ContentType.json;
        for (var i = 0; i < 15; i++) {
          r.response.write(' ');
          await r.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        await r.response.close();
      } catch (_) {
        /* client deadline */
      } finally {
        finished.complete();
      }
    };
    await expectLater(generate(), failure('resultInterrupted'));
    expect(hits.length, 1);
    expect(await dest.exists(), false);
    await finished.future;
  });
  test('manual probe sends only /models and never forwards a saved key to a new origin', () async {
    final auth = <String?>[];
    handle = (r) async {
      auth.add(r.headers.value('authorization'));
      await reply(r, {
        'data': [
          {'id': 'raw-a'},
        ],
      });
    };
    final probe = await service.probe(id: p.id, baseUrl: p.baseUrl);
    expect(probe.code, 'probeListed');
    expect(probe.listedModels, ['raw-a']);
    await service.probe(id: p.id, baseUrl: '$base/new/v1/');
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => other.close(force: true));
    other.listen((r) async {
      auth.add(r.headers.value('authorization'));
      r.response.statusCode = 404;
      await r.response.close();
    });
    await expectLater(
      service.probe(id: p.id, baseUrl: 'http://127.0.0.1:${other.port}'),
      failure('keyRequired'),
    );
    expect(auth, ['bearer mock-only', 'bearer mock-only']);
    await service.probe(
      id: p.id,
      baseUrl: 'http://127.0.0.1:${other.port}/v1',
      apiKey: 'replacement',
    );
    expect(hits, ['GET /prefix/v1/models', 'GET /new/v1/models']);
    expect(auth, [
      'bearer mock-only',
      'bearer mock-only',
      'Bearer replacement',
    ]);
    expect(vault.keys.values, ['bearer mock-only']);
  });
  Future<ProbeResult> probe() => service.probe(id: p.id, baseUrl: p.baseUrl);

  test('missing or unusable credentials never open transport', () async {
    handle = (r) => reply(r, {'data': []});
    await expectLater(service.probe(baseUrl: base), failure('keyRequired'));
    await expectLater(
      service.probe(id: p.id, baseUrl: base, apiKey: ' bEaReR '),
      failure('keyRequired'),
    );

    Future<void> refused(String code) async {
      await expectLater(probe(), failure(code));
      await expectLater(generate(), failure(code));
      expect(hits, isEmpty);
    }

    vault.failRead = true;
    await refused('credentialUnavailable');
    vault.failRead = false;
    final ref = vault.keys.keys.single;
    vault.keys.remove(ref);
    await refused('credentialUnavailable');
    for (final value in ['   ', 'Bearer ']) {
      vault.keys[ref] = value;
      await refused('keyRequired');
    }
    final row = store.get('providers', p.id)!..remove('keyRef');
    await store.put('providers', p.id, row);
    await refused('keyRequired');
  });

  test('probe imports only usable IDs in gateway order, not just 30 or image names', () async {
    final many = List.generate(42, (i) => 'vendor/text-$i');
    handle = (r) => reply(r, {
      'object': 'list',
      'data': [
        {'id': '  vendor/chat:V2  ', 'other': 'ignored'},
        null,
        42,
        {},
        {'id': 2},
        {'id': 'vendor/chat:V2'},
        {'id': 'vendor/chat:v2'},
        {'id': 'a b'},
        {'id': '  '},
        {'id': 'bad\x00'},
        {'id': 'bad\u202e'},
        {'id': 'm' * 121},
        {'id': 'mock-only'},
        for (final id in many) {'id': id},
      ],
    });
    final result = await probe();
    expect(result.code, 'probeListed');
    expect(result.listedModels, ['vendor/chat:V2', 'vendor/chat:v2', ...many]);
    expect(service.entries.single.models, ['raw-a']);
  });

  test('probe distinguishes a valid empty list, auth failures and malformed catalogs', () async {
    handle = (r) => reply(r, {'data': []});
    final empty = await probe();
    expect(empty.code, 'probeListed');
    expect(empty.listedModels, isEmpty);
    for (final (status, body, code) in [
      (401, 'upstream diagnostic: mock-only', 'probeAuth'),
      (403, '{"data":[{"id":"forbidden"}]}', 'probeAuth'),
      (500, 'mock-only', 'probeInconclusive'),
      (200, '{mock-only', 'probeInconclusive'),
      (200, '{"data":{}}', 'probeInconclusive'),
      (200, '{"data":[{}, {"id":null}]}', 'probeInconclusive'),
      (
        200,
        '{"error":"mock-only","data":[{"id":"ignored"}]}',
        'probeInconclusive',
      ),
      (200, '{"success":false,"data":[]}', 'probeInconclusive'),
    ]) {
      handle = (r) async {
        r.response.statusCode = status;
        r.response.write(body);
        await r.response.close();
      };
      final result = await probe();
      expect(result.code, code);
      expect(result.listedModels, isEmpty);
    }
  });

  test('probe never follows a redirect even on the same origin', () async {
    handle = (r) async {
      if (r.uri.path.endsWith('/models')) {
        await r.response.redirect(Uri.parse('$base/target'));
      } else {
        await reply(r, {'data': []});
      }
    };
    expect((await probe()).code, 'probeInconclusive');
    expect(hits, ['GET /prefix/v1/models']);
  });

  test('probe caps the decoded bytes including compressed responses', () async {
    final bytes = utf8.encode(
      jsonEncode({'data': [], 'padding': 'x' * (512 * 1024)}),
    );
    for (final compressed in [false, true]) {
      handle = (r) async {
        final payload = compressed ? gzip.encode(bytes) : bytes;
        if (compressed) r.response.headers.set('content-encoding', 'gzip');
        r.response.contentLength = payload.length;
        r.response.add(payload);
        await r.response.close();
      };
      final result = await probe();
      expect(result.code, 'probeInconclusive');
      expect(result.listedModels, isEmpty);
    }
  });

  test('probe deadline also closes a stalled response body', () async {
    final release = Completer<void>();
    handle = (r) async {
      r.response.write('{');
      await r.response.flush();
      await release.future;
      await r.response.close();
    };
    try {
      final result = await probe().timeout(const Duration(seconds: 18));
      expect(result.code, 'probeOffline');
      expect(result.listedModels, isEmpty);
      expect(hits, ['GET /prefix/v1/models']);
    } finally {
      release.complete();
    }
  });
}
