import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:material_ui/material_ui.dart';

import 'configuration_test.dart' show MemoryVault;

void main() {
  late IrisStore store;
  late ProviderService providers;
  late MemoryVault vault;
  setUp(() async {
    store = await IrisStore.memory();
    vault = MemoryVault();
    providers = ProviderService(store, vault: vault);
  });
  tearDown(() => store.close());
  testWidgets(
    'small-screen form preserves invalid edits and confirms Escape/back',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ProvidersPage(providers: providers)),
      );
      await tester.tap(find.text('Add provider'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Unfinished');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('provider-save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('provider-url')),
        'not-https',
      );
      final pending = find.byKey(const ValueKey('provider-model-input'));
      await tester.ensureVisible(pending);
      await tester.enterText(pending, 'image-test');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('provider-key')));
      await tester.enterText(
        find.byKey(const ValueKey('provider-key')),
        'fixture-key',
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter an HTTPS URL'), findsOneWidget);
      expect(providers.entries, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Model providers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('390px: advanced RPM shows the default, validates and saves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => providers.save(
        name: 'RPM Fixture',
        baseUrl: 'https://mock.invalid',
        models: ['raw'],
        apiKey: 'fixture-key',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: ProvidersPage(providers: providers)),
    );
    await tester.tap(find.text('RPM Fixture'));
    await tester.pumpAndSettle();
    final scroll = find
        .descendant(
          of: find.byType(ListView).last,
          matching: find.byType(Scrollable),
        )
        .first;
    final advanced = find.text('Advanced settings');
    await tester.scrollUntilVisible(advanced, 240, scrollable: scroll);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    final rpm = find.byKey(const ValueKey('provider-rpm'));
    await tester.scrollUntilVisible(rpm, 180, scrollable: scroll);
    expect(tester.widget<TextField>(rpm).controller!.text, '3');
    await tester.enterText(rpm, '601');
    final save = find.byKey(const ValueKey('provider-save'));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Enter a whole number from 1 to 600'),
      findsOneWidget,
    );
    expect(providers.entries.single.rpm, 3);
    await tester.enterText(rpm, '18');
    await tester.runAsync(() async {
      await tester.tap(save);
      for (var i = 0; i < 100 && providers.entries.single.rpm != 18; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(providers.entries.single.rpm, 18);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'editor never reveals stored credentials and delete requires confirmation',
    (tester) async {
      await tester.runAsync(
        () => providers.save(
          name: 'Local mock',
          baseUrl: 'https://mock.invalid',
          models: ['raw'],
          apiKey: 'mock-only-private',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: ProvidersPage(providers: providers)),
      );
      await tester.tap(find.text('Local mock'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .where((f) => f.obscureText)
            .single
            .controller!
            .text,
        '',
      );
      final listPosition = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(ListView).last,
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      listPosition.jumpTo(listPosition.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Delete provider'));
      final delete = find.byKey(const ValueKey('provider-delete'));
      final list = find.byType(ListView).last;
      expect(tester.getSize(delete).width, tester.getSize(list).width - 40);
      final style = tester.widget<OutlinedButton>(delete).style!;
      expect(style.shape!.resolve({}), isA<RoundedRectangleBorder>());
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(find.text('Delete provider?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(providers.entries, hasLength(1));
    },
  );
}
