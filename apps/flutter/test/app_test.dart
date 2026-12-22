import 'dart:io';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/preferences.dart';
import 'package:iris_mobile/core/runtime.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/gallery/creative.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/main.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Navigation tests exercise the route, not the filesystem's thumbnail queue.
class _NavigationMedia extends MediaLibrary {
  _NavigationMedia(super.store, super.root);
  @override
  Future<File> thumbnail(String path) => SynchronousFuture(resolve(path));
}

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _tapKey(WidgetTester tester, String key) async {
  final target = _key(key);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _expectSidebarClosed() {
  expect(_key('sidebar-open').hitTestable(), findsOneWidget);
  for (final key in [
    'sidebar-close',
    'nav-studio',
    'nav-library',
    'nav-queue',
    'nav-settings',
  ]) {
    expect(_key(key), findsNothing);
  }
}

void main() {
  late IrisRuntime runtime;
  late Directory temp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = await IrisStore.memory();
    temp = await Directory.systemTemp.createTemp('iris-ui-');
    final prefs = await AppPreferences.load(),
        providers = ProviderService(store),
        media = _NavigationMedia(store, temp);
    final studio = StudioController(store, providers, media);
    runtime = IrisRuntime(store, prefs, providers, media, studio);
    await studio.initialize();
  });
  tearDown(() async {
    await runtime.close();
    await temp.delete(recursive: true);
  });
  testWidgets(
    'library and settings match the history back toolbar under the status bar',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 28);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runtimeProvider.overrideWith((_) async => runtime)],
          child: const IrisApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Session history'));
      await tester.pumpAndSettle();
      final bar = find.byType(AppBar),
          back = find.descendant(of: bar, matching: find.byType(BackButton));
      final bounds = tester.getRect(back),
          origin = tester.getTopLeft(find.text('Conversations'));
      final color = IconTheme.of(
        tester.element(find.descendant(of: back, matching: find.byType(Icon))),
      ).color;
      await tester.tap(back);
      await tester.pumpAndSettle();
      for (final (route, title) in [
        ('nav-library', 'Library'),
        ('nav-queue', 'Generation queue'),
        ('nav-settings', 'Settings'),
      ]) {
        await _tapKey(tester, 'sidebar-open');
        await _tapKey(tester, route);
        expect(tester.getRect(back), bounds);
        expect(
          tester.getTopLeft(
            find.descendant(of: bar, matching: find.text(title)),
          ),
          origin,
        );
        expect(
          IconTheme.of(
            tester.element(
              find.descendant(of: back, matching: find.byType(Icon)),
            ),
          ).color,
          color,
        );
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(_key('studio-prompt'), findsOneWidget);
      }
    },
  );
  testWidgets(
    'sensitive gallery switch defaults off and only persists after confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runtimeProvider.overrideWith((_) async => runtime)],
          child: const IrisApp(),
        ),
      );
      await tester.pumpAndSettle();
      await _tapKey(tester, 'sidebar-open');
      await _tapKey(tester, 'nav-settings');
      const key = 'show-sensitive-materials';
      bool enabled() => tester.widget<SwitchListTile>(_key(key)).value;
      expect(enabled(), isFalse);
      await _tapKey(tester, key);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(enabled(), isFalse);
      await _tapKey(tester, key);
      await tester.tap(find.text('I am 18 or older'));
      await tester.pumpAndSettle();
      expect(enabled(), isTrue);
      final saved = await AppPreferences.load();
      expect(saved.showSensitiveMaterials, isTrue);
      saved.dispose();
      await _tapKey(tester, key);
      expect(find.byType(AlertDialog), findsNothing);
      expect(enabled(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('each creative route opens from and returns to settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWith((_) async => runtime)],
        child: const IrisApp(),
      ),
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'sidebar-open');
    await _tapKey(tester, 'nav-settings');
    expect(find.text('Edit and activate gallery templates'), findsOneWidget);
    expect(find.text('Manage style names and descriptions'), findsOneWidget);
    for (final (title, other) in [
      ('Prompt templates', 'Style presets'),
      ('Style presets', 'Prompt templates'),
    ]) {
      await tester.tap(find.text(title));
      await tester.pump();
      await tester.runAsync(() => CreativeSettings.load(runtime.store));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text(title)),
        findsOneWidget,
      );
      expect(find.text(other), findsNothing);
      expect(find.byType(TabBar), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(_key('creative-text'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text(other), findsOneWidget);
    }
  });
  testWidgets('drawer queue shows running, waiting and then the empty state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const first = {
      'id': 'one',
      'batchId': 'test',
      'index': 0,
      'status': 'sending',
      'startedAt': 123,
    };
    const second = {
      'id': 'two',
      'batchId': 'test',
      'index': 1,
      'status': 'queued',
    };
    await tester.runAsync(
      () => runtime.store.batch([
        const StoreChange.put('batches', 'test', {
          'id': 'test',
          'prompt': 'Synthetic queue fixture',
          'providerName': 'Original Provider',
          'model': 'raw-model',
          'count': 2,
        }),
        const StoreChange.put('items', 'one', first),
        const StoreChange.put('items', 'two', second),
      ]),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWith((_) async => runtime)],
        child: const IrisApp(),
      ),
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'sidebar-open');
    expect(
      tester.getCenter(_key('nav-queue')).dx,
      lessThan(tester.getCenter(_key('nav-settings')).dx),
    );
    expect(
      tester.getCenter(_key('nav-queue')).dy,
      tester.getCenter(_key('nav-settings')).dy,
    );
    await _tapKey(tester, 'nav-queue');
    expect(find.text('Generating · 1 / 2'), findsOneWidget);
    expect(find.text('Queued · 2 / 2'), findsOneWidget);
    expect(find.text('Original Provider · raw-model'), findsNWidgets(2));
    await tester.runAsync(
      () => runtime.store.batch([
        StoreChange.put('items', 'one', {...first, 'status': 'success'}),
        StoreChange.put('items', 'two', {...second, 'status': 'saving'}),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saving · 2 / 2'), findsOneWidget);
    expect(_key('queue-item-one'), findsNothing);
    await tester.runAsync(
      () => runtime.store.put('items', 'two', {...second, 'status': 'failed'}),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No image requests are running or waiting.'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _expectSidebarClosed();
    expect(tester.takeException(), isNull);
  });

  testWidgets('cold launch fills the composer without asking or generating', (
    tester,
  ) async {
    const text = 'unfinished composition';
    final r = runtime;
    await tester.runAsync(() async {
      await r.studio.setPrompt(text);
      await r.studio.setSettings({'count': 3});
      r.studio.dispose();
      final studio = StudioController(r.store, r.providers, r.media);
      await studio.initialize();
      runtime = IrisRuntime(
        r.store,
        r.preferences,
        r.providers,
        r.media,
        studio,
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWith((_) async => runtime)],
        child: const IrisApp(),
      ),
    );
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(_key('studio-prompt'));
    expect(field.controller!.text, text);
    expect(field.enabled, isTrue);
    expect(find.text('Restore draft'), findsNothing);
    expect(find.byTooltip('Generate 3'), findsOneWidget);
    expect(r.store.all('items'), isEmpty);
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
      _expectSidebarClosed();
      await _tapKey(tester, 'sidebar-open');
      expect(_key('history-${runtime.studio.activeId}'), findsNothing);
      expect(
        find.text('Your sessions appear here after you start creating.'),
        findsOneWidget,
      );
      await _tapKey(tester, 'nav-settings');
      expect(_key('back-to-studio'), findsOneWidget);
      expect(_key('sidebar-open'), findsNothing);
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
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('新增供应商'), findsNothing);
      expect(find.text('本机与隐私'), findsOneWidget);
      await _tapKey(tester, 'back-to-studio');
      _expectSidebarClosed();
      expect(_key('studio-prompt').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'library pops to the same studio; the drawer can then reopen history',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final freshId = runtime.studio.activeId;
      const target = 'older';
      await tester.runAsync(
        () => runtime.store.batch([
          for (final (id, time) in [(target, 1000), ('newer', 2000)])
            StoreChange.put('sessions', id, {
              'title': 'Session $id',
              'createdAt': time,
              'updatedAt': time,
            }),
          StoreChange.put('images', 'artwork', {
            'path': 'images/artwork.png',
            'width': 64,
            'height': 64,
            'createdAt': 2000,
          }),
          StoreChange.put('drafts', target, {
            'owner': target,
            'prompt': 'Resume this sketch',
          }),
        ]),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runtimeProvider.overrideWith((_) async => runtime)],
          child: const IrisApp(),
        ),
      );
      await tester.pumpAndSettle();
      _expectSidebarClosed();
      await _tapKey(tester, 'sidebar-open');
      for (final key in ['nav-studio', 'nav-library', 'nav-settings']) {
        expect(
          find.descendant(of: find.byType(Drawer), matching: _key(key)),
          findsOneWidget,
        );
      }
      expect(_key('history-$freshId'), findsNothing);
      expect(
        tester.getTopLeft(_key('history-newer')).dy,
        lessThan(tester.getTopLeft(_key('history-$target')).dy),
      );
      await _tapKey(tester, 'nav-library');
      expect(find.byType(LibraryPage), findsOneWidget);
      expect(_key('back-to-studio'), findsOneWidget);
      expect(_key('sidebar-open'), findsNothing);
      await _tapKey(tester, 'library-select');
      await tester.tap(_key('artwork'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_key('library-cancel-selection'), findsNothing);
      expect(_key('library-select'), findsOneWidget);
      expect(_key('artwork'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      _expectSidebarClosed();
      expect(runtime.studio.activeId, freshId);
      await _tapKey(tester, 'sidebar-open');
      await _tapKey(tester, 'nav-settings');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      _expectSidebarClosed();
      await _tapKey(tester, 'sidebar-open');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      _expectSidebarClosed();
      await _tapKey(tester, 'sidebar-open');
      await _tapKey(tester, 'history-$target');
      // The runtime was created in setUp, outside the widget test's fake clock.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      _expectSidebarClosed();
      expect(runtime.studio.activeId, target);
      expect(_key('studio-prompt').hitTestable(), findsOneWidget);
      expect(_key('history-$target'), findsNothing);
      expect(
        tester.widget<TextField>(_key('studio-prompt')).controller?.text,
        'Resume this sketch',
      );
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
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('studio-prompt')))
            .decoration
            ?.hintText,
        '描述画面、光线、构图与质感…',
      );
      expect(
        Theme.of(tester.element(find.byKey(const ValueKey('studio-prompt'))))
            .brightness,
        Brightness.dark,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('studio-send')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('studio-send')).hitTestable(),
        findsOneWidget,
      );
      dispatcher.localesTestValue = [const Locale('en')];
      dispatcher.platformBrightnessTestValue = Brightness.light;
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('studio-prompt')))
            .decoration
            ?.hintText,
        'Describe the scene, light and texture…',
      );
      expect(
        Theme.of(tester.element(find.byKey(const ValueKey('studio-prompt'))))
            .brightness,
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
    expect(_key('studio-prompt'), findsOneWidget);
    _expectSidebarClosed();
  });
}
