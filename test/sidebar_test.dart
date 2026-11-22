import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/sidebar.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/l10n/strings.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';
import 'package:material_ui/material_ui.dart';

import 'support/widget_store.dart';

class _SidebarMedia extends MediaLibrary {
  _SidebarMedia(IrisStore store) : super(store, Directory.systemTemp);
  @override
  Future<void> collectOrphans() async {}
}

Finder _key(String id) => find.byKey(ValueKey(id));
Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('fixed settings gear and long-press conversation actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 750);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const title =
        'A long custom title that should stay on a single line even on a compact phone';
    final store = WidgetStore(), media = _SidebarMedia(store);
    final studio = StudioController(store, ProviderService(store), media);
    addTearDown(studio.dispose);
    await store.batch([
      for (var i = 0; i < 30; i++)
        StoreChange.put('sessions', 's$i', {
          'title': i == 0 ? title : 'Session $i',
          'createdAt': 1,
          'updatedAt': 200 - i,
        }),
      StoreChange.put('images', 'keep', {
        'sessionId': 's0',
        'prompt': 'Keep original',
      }),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [
          ...GlobalMaterialLocalizations.delegates,
          Strings.delegate,
        ],
        supportedLocales: Strings.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          drawer: IrisSidebar(
            studio: studio,
            index: 0,
            onClose: () {},
            onDestination: (_) {},
            onHistory: studio.openSession,
          ),
          body: Builder(
            builder: (ctx) =>
                SidebarButton(onPressed: () => Scaffold.of(ctx).openDrawer()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final originalId = studio.activeId;
    await _tapKey(tester, 'sidebar-open');
    final tile = _key('history-s0'), gear = _key('nav-settings');
    expect(find.text('CONVERSATIONS'), findsOneWidget);
    expect(
      find.descendant(of: gear, matching: find.byIcon(Icons.settings_outlined)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: gear, matching: find.byType(Text)),
      findsNothing,
    );
    final bounds = tester.getRect(find.byType(Drawer)),
        gearRect = tester.getRect(gear);
    expect(bounds.right - gearRect.right, lessThan(25));
    expect(bounds.bottom - gearRect.bottom, lessThan(25));
    final listTile = tester.widget<ListTile>(
      find.descendant(of: tile, matching: find.byType(ListTile)),
    );
    expect(listTile.leading, isNull);
    expect((listTile.title as Text).maxLines, 1);
    expect((listTile.title as Text).overflow, TextOverflow.ellipsis);
    await tester.drag(tile, const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(tester.getRect(gear), gearRect);
    await tester.drag(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(CustomScrollView),
      ),
      const Offset(0, 1200),
    );
    await tester.pumpAndSettle();
    Future<void> menu() async {
      await tester.longPress(tile);
      await tester.pumpAndSettle();
    }

    await menu();
    expect(studio.activeId, originalId);
    await _tapKey(tester, 'history-action-rename');
    final input = _key('history-rename-input');
    final width = tester.getSize(input).width;
    expect(find.text('Rename session'), findsNothing);
    final label = find.text('New name'), save = _key('history-rename-save');
    expect(label, findsOneWidget);
    final fieldRect = tester.getRect(input);
    expect(tester.getRect(label).left, fieldRect.left);
    expect(fieldRect.top - tester.getRect(label).bottom, 8);
    expect(tester.getRect(save).right, fieldRect.right);
    expect(tester.getRect(save).top - fieldRect.bottom, 12);
    // With the keyboard open, the actions must still be reachable without resizing the field.
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(750 - 320));
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: input, matching: find.byType(TextField)),
          )
          .maxLength,
      isNull,
    );
    await tester.enterText(input, '   ');
    await _tapKey(tester, 'history-rename-save');
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(tester.getSize(input).width, width);
    final newName = '山谷日落🌄' * 40;
    await tester.enterText(input, newName);
    await tester.pumpAndSettle();
    expect(tester.getSize(input).width, width);
    await _tapKey(tester, 'history-rename-save');
    await tester.pumpAndSettle();
    expect(store.get('sessions', 's0')!['title'], newName);
    expect(store.get('sessions', 's0')!['updatedAt'], 200);
    await menu();
    await _tapKey(tester, 'history-action-delete');
    await _tapKey(tester, 'history-dialog-cancel');
    expect(tile, findsOneWidget);
    await menu();
    await _tapKey(tester, 'history-action-delete');
    await _tapKey(tester, 'history-delete-confirm');
    await tester.pumpAndSettle();
    expect(tile, findsNothing);
    expect(store.get('images', 'keep'), isNotNull);
    expect(tester.takeException(), isNull);
  });
}
