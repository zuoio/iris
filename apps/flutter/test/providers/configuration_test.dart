import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/providers/providers.dart';

class MemoryVault implements ProviderVault {
  final keys = <String, String>{};
  bool failRead = false;
  bool failWrite = false;
  bool failDelete = false;
  @override
  Future<String?> read(String ref) async {
    if (failRead) throw StateError('private vault diagnostic');
    return keys[ref];
  }

  @override
  Future<void> write(String ref, String value) async {
    if (failWrite) throw StateError('mock');
    keys[ref] = value;
  }

  @override
  Future<void> delete(String ref) async {
    if (failDelete) throw StateError('mock');
    keys.remove(ref);
  }
}

Matcher failure(String code, {bool uncertain = false}) => throwsA(
  isA<GenerationFailure>()
      .having((e) => e.code, 'code', code)
      .having((e) => e.uncertain, 'uncertain', uncertain),
);

// Fault injection at the commit boundary; successful reads/writes still use SQLite.
class _FailingMetadata implements IrisStore {
  _FailingMetadata(this.db);
  final IrisStore db;
  bool fail = false;
  @override
  List<Map<String, dynamic>> all(String bucket) => db.all(bucket);
  @override
  Map<String, dynamic>? get(String bucket, String id) => db.get(bucket, id);
  @override
  Future<void> put(String bucket, String id, Map<String, dynamic> value) async {
    if (fail && bucket == 'providers') throw StateError('mock disk failure');
    await db.put(bucket, id, value);
  }

  @override
  Future<void> remove(String bucket, String id) => db.remove(bucket, id);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late IrisStore store;
  late MemoryVault vault;
  late ProviderService service;
  setUp(() async {
    store = await IrisStore.memory();
    vault = MemoryVault();
    service = ProviderService(store, vault: vault);
  });
  tearDown(() => store.close());
  Future<ProviderConfig> save({
    String? id,
    String name = 'Studio',
    String url = 'https://mock.invalid/prefix/v1/images/generations/',
    String key = '',
    List<String> models = const ['image-a'],
    int? rpm,
  }) => service.save(
    id: id,
    name: name,
    baseUrl: url,
    models: models,
    apiKey: key,
    rpm: rpm,
  );
  test(
    'provider RPM defaults, enforces its range, and survives other edits',
    () async {
      final p = await save(key: 'mock-only');
      expect(p.rpm, 3);
      for (final invalid in [0, -1, maxProviderRpm + 1]) {
        await expectLater(save(id: p.id, rpm: invalid), failure('rpmSetting'));
      }
      expect((await save(id: p.id, rpm: 17)).rpm, 17);
      expect((await save(id: p.id, name: 'Renamed')).rpm, 17);
      await service.setEnabled(p.id, false);
      expect(service.entries.single.rpm, 17);
      expect(store.get('providers', p.id)?['rpm'], 17);
    },
  );

  test(
    'origin-scoped credential rotation, recovery journal and replacement',
    () async {
      final p = await save(key: 'mock-only-A');
      expect(p.baseUrl, 'https://mock.invalid/prefix/v1');
      expect(p.hasApiKey, isTrue);
      expect(
        jsonEncode([for (final b in store.buckets) store.all(b)]),
        isNot(contains('mock-only')),
      );
      await save(id: p.id, url: 'https://mock.invalid/new/images/edits');
      expect(vault.keys.values, ['mock-only-A']);
      vault.failWrite = true;
      await expectLater(
        save(id: p.id, name: 'Not committed', key: 'mock-only-B'),
        failure('configurationWrite'),
      );
      expect(service.entries.single.name, 'Studio');
      expect(vault.keys.values, ['mock-only-A']);
      vault.failWrite = false;
      vault.failDelete = true;
      await save(id: p.id, key: 'mock-only-B');
      expect(vault.keys.length, 2);
      vault.failDelete = false;
      await ProviderService(store, vault: vault).cleanUnusedCredentials();
      expect(vault.keys.values, ['mock-only-B']);
      const other = 'https://mock.invalid:444';
      await expectLater(save(id: p.id, url: other), failure('keyRequired'));
      expect(vault.keys.values, ['mock-only-B']);
      expect(service.entries.single.baseUrl, p.baseUrl);
      await save(id: p.id, url: other, key: 'mock-only-C');
      expect(vault.keys.values, ['mock-only-C']);
      await service.remove(p.id);
      expect(vault.keys, isEmpty);
    },
  );
  test('new and legacy keyless entries need an explicit key', () async {
    for (final key in ['', '  ', ' BeArEr  ']) {
      await expectLater(save(key: key), failure('keyRequired'));
    }
    expect(service.entries, isEmpty);
    expect(vault.keys, isEmpty);
    for (final id in ['repair', 'discard']) {
      await store.put('providers', id, {
        'id': id,
        'name': id,
        'baseUrl': 'https://mock.invalid',
        'enabled': true,
        'models': ['image-a'],
      });
    }
    final old = service.entries.firstWhere((p) => p.id == 'repair');
    expect(service.canReuseKey(old, old.baseUrl), isFalse);
    await expectLater(save(id: old.id), failure('keyRequired'));
    expect((await save(id: old.id, key: 'mock-only')).hasApiKey, isTrue);
    await service.remove('discard');
    expect(service.entries.single.id, old.id);
  });
  test('reuse eligibility compares validated, normalized origins', () async {
    final p = await save(key: 'mock-only');
    expect(service.canReuseKey(null, p.baseUrl), isFalse);
    expect(
      service.canReuseKey(p, ' https://MOCK.invalid:443/v2/images/edits/ '),
      isTrue,
    );
    for (final url in [
      '',
      'https://mock.invalid:444',
      'https://else.invalid',
      'http://mock.invalid',
      'https://mock.invalid/?q=x',
      'https://user@mock.invalid',
    ]) {
      expect(service.canReuseKey(p, url), isFalse);
    }
    await expectLater(save(id: p.id, key: 'Bearer '), failure('keyRequired'));
    expect(vault.keys.values, ['mock-only']);
  });
  test(
    'policy, uniqueness and capacity are checked in the serialized write',
    () async {
      final p = await save(key: 'mock-only');
      await expectLater(save(name: 'sTUDIO'), failure('duplicateName'));
      for (final url in [
        'http://localhost/v1',
        'http://127.0.0.1',
        'https://a:b@mock.invalid',
        'https://mock.invalid?q=1',
        'https://mock.invalid/#f',
        'file:///x',
      ]) {
        await expectLater(save(id: p.id, url: url), failure('baseUrl'));
      }
      expect(
        ProviderService(
          store,
          allowLoopbackHttp: true,
        ).normalizeBaseUrl('http://[::1]/v1/'),
        'http://[::1]/v1',
      );
      expect(
        () => ProviderService(
          store,
          allowLoopbackHttp: true,
        ).normalizeBaseUrl('http://10.0.2.2/v1'),
        throwsA(isA<GenerationFailure>()),
      );
      await expectLater(
        save(id: p.id, models: List.generate(31, (i) => '$i')),
        failure('models'),
      );
      await expectLater(save(id: p.id, models: ['a', 'a']), failure('models'));
      await Future.wait(
        List.generate(19, (i) => save(name: 'mock$i', key: 'mock-only')),
      );
      await expectLater(save(name: 'extra'), failure('providerLimit'));
      await service.setEnabled(p.id, false);
      expect(service.entries.firstWhere((e) => e.id == p.id).enabled, isFalse);
      await service.remove(p.id);
      expect(service.entries.length, 19);
    },
  );
  test(
    'saved selections use normalized case-sensitive IDs and keep the 30 limit',
    () async {
      final thirty = [
        '  vendor/chat:V2  ',
        'vendor/chat:v2',
        ...List.generate(28, (i) => 'm$i'),
      ];
      final p = await save(models: thirty, key: 'mock-only');
      expect(p.models, thirty.map((id) => id.trim()));
      for (final bad in [
        [...thirty, 'overflow'],
        [' m', 'm '],
        ['  '],
        ['two words'],
        ['a\u0000b'],
        ['a\u202eb'],
        ['m' * 121],
      ]) {
        await expectLater(save(id: p.id, models: bad), failure('models'));
        expect(service.entries.single.models, p.models);
      }
    },
  );
  test(
    'probe rejects non-HTTPS and unsafe bases before opening transport',
    () async {
      for (final url in [
        'http://127.0.0.1/v1',
        'https://key@mock.invalid/v1',
        'https://mock.invalid/v1?key=mock',
        'https://mock.invalid/v1#key',
      ]) {
        await expectLater(service.probe(baseUrl: url), failure('baseUrl'));
      }
    },
  );
  test('stale retry fails before transport', () async {
    final p = await save(key: 'mock-only');
    Future<File> send() => service.generate(
      providerId: p.id,
      expectedBaseUrl: p.baseUrl,
      model: 'image-a',
      prompt: 'test',
      size: '1024x1024',
      quality: 'auto',
      references: [],
      destination: File('unused'),
    );
    await save(id: p.id, url: 'https://different.invalid', key: 'mock-other');
    await expectLater(send(), failure('endpointChanged'));
    await save(id: p.id, models: ['image-b'], key: 'mock-original');
    await expectLater(send(), failure('modelUnavailable'));
    await service.setEnabled(p.id, false);
    await expectLater(send(), failure('providerUnavailable'));
    await service.remove(p.id);
    await expectLater(send(), failure('providerUnavailable'));
  });
  test(
    'failed metadata commits never publish new credentials or clear old ones',
    () async {
      final faulty = _FailingMetadata(store);
      service = ProviderService(faulty, vault: vault);
      faulty.fail = true;
      await expectLater(
        save(key: 'mock-only-new'),
        failure('configurationWrite'),
      );
      expect(vault.keys, isEmpty);
      expect(service.entries, isEmpty);
      faulty.fail = false;
      final existing = await save(key: 'mock-only-original');
      faulty.fail = true;
      await expectLater(
        save(id: existing.id, key: 'mock-only-replaced'),
        failure('configurationWrite'),
      );
      await expectLater(
        save(id: existing.id, name: 'Renamed'),
        failure('configurationWrite'),
      );
      expect(service.entries.single.hasApiKey, isTrue);
      expect(vault.keys.values, ['mock-only-original']);
    },
  );
}
