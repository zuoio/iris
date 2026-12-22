import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/core/theme.dart';
import 'package:iris_mobile/gallery/catalog.dart';
import 'package:iris_mobile/gallery/creative.dart';
import 'package:iris_mobile/gallery/gallery_page.dart';
import 'package:iris_mobile/gallery/repository.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/controller.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late IrisStore store;
  late StudioController studio;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('iris-gallery-ui');
    store = await IrisStore.memory();
    final media = MediaLibrary(store, temp);
    final catalog = GalleryCatalog([
      for (final depth in [false, true])
        for (final view in ['正面', '侧面'])
          GalleryItem({
            'category': 'pose',
            'groupId': 'pose',
            'groupName': 'Lean',
            'id': '$view$depth',
            'name': 'Lean $view',
            'view': view,
            'description': 'Test',
            'size': 0,
            'hash': 'mock',
            'poseImage': depth ? 'depth' : 'model',
            'facets': {
              'view': [view],
              'system': ['全身单人'],
              'classification': ['站姿'],
            },
            'thumbnailUrl': 'https://example.invalid/thumb.png',
          }),
    ]);
    studio = StudioController(
      store,
      ProviderService(store),
      media,
      gallery: GalleryRepository(media, loadCatalog: () async => catalog),
    );
    await CreativeSettings.load(store);
  });
  tearDown(() async {
    studio.dispose();
    await store.close();
    await temp.delete(recursive: true);
  });
  testWidgets(
    'sensitive favorites and picks stay saved but hidden unless opted in',
    (tester) async {
      final full = await studio.gallery.catalog();
      final item = full.byId.values.first;
      item.data['sensitive'] = true;
      await tester.runAsync(() async {
        await studio.gallery.favorite(item, true);
        await studio.gallery.remember(item.kind, item);
      });
      for (final enabled in [false, true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: GalleryPage(
              key: ValueKey(enabled),
              studio: studio,
              onStudio: () {},
              showSensitive: enabled,
            ),
          ),
        );
        await tester.runAsync(() => CreativeSettings.load(store));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pose'));
        await tester.pumpAndSettle();
        expect(find.byType(InputChip), enabled ? findsOneWidget : findsNothing);
        expect(find.text('全身单人'), enabled ? findsOneWidget : findsNothing);
        await tester.tap(find.text('Favorites'));
        await tester.pumpAndSettle();
        expect(
          find.byTooltip('Remove from favorites'),
          enabled ? findsOneWidget : findsNothing,
        );
        expect(find.byType(Image), enabled ? findsWidgets : findsNothing);
        expect(studio.gallery.selection(full)[item.kind]?.id, item.id);
        expect(studio.gallery.favorites, contains(item.favoriteKey));
      }
    },
  );
  testWidgets('favorites and exact depth selection survive leaving the route', (
    tester,
  ) async {
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: GalleryPage(studio: studio, onStudio: () {}),
        ),
      );
      await tester.runAsync(() => CreativeSettings.load(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pose'));
      await tester.pumpAndSettle();
    }

    Future<void> save(Finder target) async {
      await tester.runAsync(() async {
        await tester.tap(target);
        await studio.gallery.saved;
      });
      await tester.pumpAndSettle();
    }

    await open();
    await save(find.byTooltip('Add to favorites'));
    await save(find.text('Select'));
    await save(find.text('Depth'));
    await tester.pumpWidget(const SizedBox());
    await open();
    expect(find.text('Selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('正面true')), findsOneWidget);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    await save(find.byTooltip('Remove from favorites'));
    expect(find.textContaining('Tap the heart'), findsOneWidget);
    expect(find.byType(InputChip), findsOneWidget);
  });
  testWidgets('page buttons and validated jump use 30 groups per page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final index = await studio.gallery.catalog();
    for (var i = 0; i < 61; i++) {
      final item = GalleryItem({
        'category': 'person',
        'id': 'p$i',
        'name': 'sample',
        'description': '',
        'thumbnailUrl': 'https://example.invalid/thumb.png',
      });
      index.groups[item.kind]![item.id] = [item];
    }
    await tester.pumpWidget(
      MaterialApp(
        home: GalleryPage(studio: studio, onStudio: () {}),
      ),
    );
    await tester.runAsync(() => CreativeSettings.load(store));
    await tester.pumpAndSettle();
    Future<void> end() async {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
      await tester.pumpAndSettle();
    }

    await end();
    expect(find.byKey(const ValueKey('p29')), findsOneWidget);
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('p30')), findsOneWidget);
    await end();
    await tester.tap(find.text('3 pages'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    await tester.enterText(find.byType(TextFormField), '4');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a page from 1 to 3'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '3');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('p60')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final en in [false, true]) {
    testWidgets('browse, preview, select, search and cancel upload ($en)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(en ? 320 : 390, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String t(String zh, String english) => en ? english : zh;
      await tester.pumpWidget(
        MaterialApp(
          theme: irisTheme(en ? Brightness.dark : Brightness.light),
          locale: Locale(t('zh', 'en')),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: GalleryPage(studio: studio, onStudio: () {}),
        ),
      );
      await tester.runAsync(() => CreativeSettings.load(store));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text(t('姿势', 'Pose')));
      expect(find.text('Lean'), findsNothing);
      expect(find.text('Test'), findsNothing);
      expect(find.byTooltip(t('切换视角', 'Change view')), findsNothing);
      final tab = find.text(t('姿势', 'Pose'));
      final cs = Theme.of(tester.element(tab)).colorScheme;
      Color? textColor(Finder finder) => tester
          .widget<RichText>(
            find.descendant(of: finder, matching: find.byType(RichText)),
          )
          .text
          .style
          ?.color;
      expect(textColor(tab), cs.onPrimary);
      final model = find.text(t('白模', 'Model')),
          depth = find.text(t('深度', 'Depth'));
      expect(find.byType(Switch), findsNothing);
      expect(textColor(model), cs.tertiary);
      expect(textColor(depth), cs.onSurfaceVariant);
      expect(
        tester.getCenter(model).dy,
        closeTo(tester.getCenter(find.byType(TextField)).dy, 2),
      );
      expect(
        tester.getCenter(find.text('全身单人')).dy,
        greaterThan(tester.getCenter(find.text('正面')).dy),
      );
      await tester.ensureVisible(find.text('全身单人'));
      await tester.pumpAndSettle();
      await tap(find.text('全身单人'));
      expect(textColor(find.text('全身单人')), cs.onPrimary);
      await tap(depth);
      expect(textColor(depth), cs.tertiary);
      expect(textColor(model), cs.onSurfaceVariant);
      await tap(find.byKey(const ValueKey('正面true')));
      expect(find.text('Lean'), findsOneWidget);
      expect(find.text('Test'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Lean')).dy,
        greaterThan(tester.getCenter(find.byType(Scaffold).last).dy),
      );
      expect(textColor(depth), cs.tertiary);
      await tap(model);
      expect(textColor(model), cs.tertiary);
      await tap(depth);
      await tap(find.widgetWithText(ChoiceChip, '侧面'));
      await tap(find.text(t('选择素材', 'Select')));
      expect(find.textContaining(' · 侧面 · '), findsOneWidget);
      await tap(find.text(t('人物', 'Person')));
      await tap(find.text(t('姿势', 'Pose')));
      expect(find.text(t('已选择', 'Selected')), findsOneWidget);
      expect(textColor(find.text(t('已选择', 'Selected'))), cs.onPrimary);
      await tap(find.byTooltip(t('视角', 'View')));
      await tap(find.widgetWithText(CheckedPopupMenuItem<String>, '正面'));
      expect(find.textContaining(' · 正面 · '), findsOneWidget);
      await tap(find.byTooltip(t('画风预设', 'Style presets')));
      await tap(
        find.widgetWithText(
          CheckedPopupMenuItem<String>,
          t('无预设', 'No preset'),
        ),
      );
      await tester.enterText(find.byType(TextField), 'nomatch');
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      expect(find.textContaining(t('没有匹配', 'No matches')), findsOneWidget);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      await tap(find.byTooltip(t('上传素材', 'Add material')));
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.enterText(find.byType(TextFormField).last, 'sample');
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      final choose = find.text(t('选择图片', 'Choose image'));
      expect(choose.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(choose).dy, lessThan(460));
      await tap(find.text(t('取消', 'Cancel')));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      await tap(find.byTooltip(t('上传素材', 'Add material')));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(studio.pendingPickerToken, isNull);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await studio.gallery.saved;
      expect(store.get('gallerySelection', 'pose')?['item'], '正面true');
      await store.close();
      expect(tester.takeException(), isNull);
    });
  }
}
