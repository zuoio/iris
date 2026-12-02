import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:material_ui/material_ui.dart';

import '../support/widget_store.dart';
import 'configuration_test.dart' show MemoryVault;

class _FixtureService extends ProviderService {
  _FixtureService(super.store) : super(vault: MemoryVault());
  var result = const ProbeResult(
    'probeListed',
    listedModels: ['already', 'studio-image', 'studio-edit', 'chat-only'],
  );
  int calls = 0;
  String? lastUrl;
  @override
  Future<ProbeResult> probe({
    String? id,
    required String baseUrl,
    String apiKey = '',
  }) async {
    calls++;
    lastUrl = baseUrl;
    return result;
  }
}

Finder key(String id) => find.byKey(ValueKey(id));
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'compact rows edit an alias and remove a model only in the draft',
    (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = WidgetStore();
      addTearDown(store.dispose);
      final service = _FixtureService(store);
      await service.save(
        name: 'Catalog',
        baseUrl: 'https://demo.invalid/v1',
        apiKey: 'fixture-key',
        models: ['paint-a', 'paint-b'],
        labels: {'paint-a': 'A'},
      );
      await t.pumpWidget(MaterialApp(home: ProvidersPage(providers: service)));
      await tap(t, find.text('Catalog'));
      expect(find.text('Clear saved key'), findsNothing);
      final url = key('provider-url');
      await t.enterText(url, 'https://other.invalid/v1');
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(key('provider-save')).onPressed, isNull);
      await t.enterText(url, 'https://demo.invalid/v1');
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(key('provider-save')).onPressed, isNotNull);
      await t.drag(find.byType(ListView).last, const Offset(0, -420));
      await t.pumpAndSettle();
      await t.ensureVisible(key('model-row-paint-a'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: key('model-row-paint-a'),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: key('model-row-paint-a'),
          matching: find.text('Image'),
        ),
        findsOneWidget,
      );
      await tap(t, key('model-edit-paint-a'));
      await t.enterText(key('model-label-input'), 'New alias');
      await tap(t, key('model-label-apply'));
      await tap(t, key('model-remove-paint-b'));
      expect(key('model-row-paint-b'), findsNothing);
      expect(service.entries.single.models, hasLength(2));
      await tap(t, key('provider-save'));
      expect(service.entries.single.labels['paint-a'], 'New alias');
      expect(service.entries.single.models, ['paint-a']);
    },
  );
  testWidgets('one remaining slot can be reassigned but not overfilled', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = WidgetStore();
    addTearDown(store.dispose);
    final service = _FixtureService(store);
    await service.save(
      name: 'Cap',
      apiKey: 'fixture-key',
      baseUrl: 'https://demo.invalid/v1',
      models: List.generate(29, (i) => 'model-$i'),
    );
    await t.pumpWidget(MaterialApp(home: ProvidersPage(providers: service)));
    await tap(t, find.text('Cap'));
    await tap(t, key('provider-fetch-models'));
    await tap(t, key('candidate-studio-image'));
    expect(
      t.widget<CheckboxListTile>(key('candidate-studio-edit')).onChanged,
      isNull,
    );
    await tap(t, key('candidate-studio-image'));
    await tap(t, key('candidate-studio-edit'));
    await tap(t, key('model-import-apply'));
    await tap(t, key('provider-save'));
    expect(service.entries.single.models, hasLength(30));
    expect(service.entries.single.models.last, 'studio-edit');
  });
  testWidgets(
    'discovery only adds selected IDs to the draft and preserves model aliases',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = WidgetStore();
      addTearDown(store.dispose);
      final service = _FixtureService(store);
      await service.save(
        name: 'Mock gallery',
        apiKey: 'fixture-key',
        baseUrl: 'https://mock.invalid/gateway/v1',
        models: ['already'],
        labels: {'already': 'My label'},
      );
      await t.pumpWidget(MaterialApp(home: ProvidersPage(providers: service)));
      await tap(t, find.text('Mock gallery'));
      await tap(t, key('provider-fetch-models'));
      expect(service.lastUrl, 'https://mock.invalid/gateway/v1');
      expect(
        t.widget<CheckboxListTile>(key('candidate-already')).onChanged,
        isNull,
      );
      await t.enterText(key('model-search'), 'studio');
      await t.pumpAndSettle();
      expect(key('candidate-chat-only'), findsNothing);
      await tap(t, key('candidate-studio-image'));
      await tap(t, key('model-import-apply'));
      expect(service.entries.single.models, ['already']);
      await tap(t, key('provider-fetch-models'));
      expect(
        t.widget<CheckboxListTile>(key('candidate-studio-image')).onChanged,
        isNull,
      );
      await tap(t, key('candidate-chat-only'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, key('provider-save'));
      expect(service.entries.single.models, ['already', 'studio-image']);
      expect(service.entries.single.labels['already'], 'My label');
      expect(service.calls, 2);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('empty or rejected catalog does not prevent manual setup', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = WidgetStore();
    addTearDown(store.dispose);
    final service = _FixtureService(store);
    await t.pumpWidget(MaterialApp(home: ProvidersPage(providers: service)));
    await tap(t, find.text('Add provider'));
    await t.enterText(key('provider-name'), 'Manual');
    await t.enterText(key('provider-url'), 'https://demo.invalid/v1');
    expect(
      t.widget<OutlinedButton>(key('provider-fetch-models')).onPressed,
      isNull,
    );
    await t.enterText(key('provider-key'), 'fixture-key');
    await t.pumpAndSettle();
    service.result = const ProbeResult('probeAuth');
    await tap(t, key('provider-fetch-models'));
    expect(key('model-search'), findsNothing);
    expect(
      find.textContaining('You can still add models manually.'),
      findsOneWidget,
    );
    expect(service.entries, isEmpty);
    service.result = const ProbeResult('probeListed');
    await tap(t, key('provider-fetch-models'));
    expect(service.entries, isEmpty);
    expect(key('model-search'), findsNothing);
    final model = key('provider-model-input');
    await t.ensureVisible(model);
    await t.enterText(model, 'custom-1');
    await tap(t, key('provider-model-add'));
    await tap(t, key('provider-save'));
    expect(service.entries.single.models, ['custom-1']);
    expect(t.takeException(), isNull);
  });
}
