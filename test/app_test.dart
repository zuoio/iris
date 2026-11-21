import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/preferences.dart';
import 'package:iris_mobile/core/runtime.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/main.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late IrisRuntime runtime;
  late Directory temp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = await IrisStore.memory();
    temp = await Directory.systemTemp.createTemp('iris-ui-');
    final prefs = await AppPreferences.load(),
        providers = ProviderService(store),
        media = MediaLibrary(store, temp);
    final studio = StudioController(store, providers, media);
    runtime = IrisRuntime(store, prefs, providers, media, studio);
    await studio.initialize();
  });
  tearDown(() async {
    await runtime.close();
    await temp.delete(recursive: true);
  });
  testWidgets(
    'compact phone: navigation, language, appearance and local settings',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runtimeProvider.overrideWith((_) async => runtime)],
          child: const IrisApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('简体中文'));
      await tester.pumpAndSettle();
      expect(find.text('本机与隐私'), findsOneWidget);
      await tester.tap(find.text('外观'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('模型供应商'))).brightness,
        Brightness.dark,
      );
      final prefs = await AppPreferences.load();
      expect(prefs.language, 'zh');
      expect(prefs.mode, ThemeMode.dark);
      prefs.dispose();
      await tester.tap(find.text('模型供应商'));
      await tester.pumpAndSettle();
      expect(find.text('新增供应商'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'follows system changes, falls back to Chinese, and remains usable with the keyboard',
    (tester) async {
      final dispatcher = tester.platformDispatcher;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      dispatcher.localesTestValue = [const Locale('ja')];
      dispatcher.textScaleFactorTestValue = 1.6;
      dispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.view.reset);
      addTearDown(dispatcher.clearLocalesTestValue);
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      addTearDown(dispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runtimeProvider.overrideWith((_) async => runtime)],
          child: const IrisApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('提示词'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('提示词'))).brightness,
        Brightness.dark,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('生成 1 张'));
      await tester.pumpAndSettle();
      expect(find.text('生成 1 张').hitTestable(), findsOneWidget);
      dispatcher.localesTestValue = [const Locale('en')];
      dispatcher.platformBrightnessTestValue = Brightness.light;
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('Prompt'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.text('Prompt'))).brightness,
        Brightness.light,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('failed startup offers retry and does not reset data', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runtimeProvider.overrideWith((_) async {
            if (++attempts == 1) throw StateError('test');
            return runtime;
          }),
        ],
        child: const IrisApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nav-studio')), findsOneWidget);
  });
}
