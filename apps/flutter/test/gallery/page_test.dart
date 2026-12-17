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
      await tap(find.text('Lean'));
      await tap(find.text(t('深度', 'Depth')));
      await tap(find.widgetWithText(ChoiceChip, '侧面'));
      await tap(find.text(t('选择素材', 'Select')));
      expect(find.textContaining('Lean 侧面'), findsOneWidget);
      await tap(find.text(t('人物', 'Person')));
      await tap(find.widgetWithText(ChoiceChip, t('姿势', 'Pose')));
      expect(find.text(t('已选择', 'Selected')), findsOneWidget);
      await tap(find.byTooltip(t('切换视角', 'Change view')));
      await tap(find.text('正面'));
      expect(find.textContaining('Lean 正面'), findsOneWidget);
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
      await tap(find.text(t('取消', 'Cancel')));
      expect(studio.pendingPickerToken, isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
