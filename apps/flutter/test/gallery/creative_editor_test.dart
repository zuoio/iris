import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/core/theme.dart';
import 'package:iris_mobile/gallery/creative.dart';
import 'package:iris_mobile/settings/creative_editor.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late IrisStore store;
  setUp(() async {
    store = await IrisStore.memory();
    await CreativeSettings.load(store);
  });
  tearDown(() async => store.close());
  for (final en in [false, true]) {
    testWidgets(
      'save, activate, validate and leave independent editors ($en)',
      (tester) async {
        tester.view.physicalSize = Size(en ? 320 : 390, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        String t(String zh, String english) => en ? english : zh;
        final nav = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: irisTheme(en ? Brightness.dark : Brightness.light),
            locale: Locale(t('zh', 'en')),
            supportedLocales: const [Locale('zh'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            navigatorKey: nav,
            home: const Scaffold(body: Text('Settings home')),
            routes: {
              for (final section in CreativeSection.values)
                '/${section.name}': (_) =>
                    CreativeEditor(store: store, section: section),
            },
          ),
        );
        Future<void> loaded() async {
          await tester.runAsync(() => CreativeSettings.load(store));
          await tester.pumpAndSettle();
        }

        nav.currentState!.pushNamed('/templates');
        await tester.pump();
        await loaded();
        expect(find.text(t('提示词模板', 'Prompt templates')), findsOneWidget);
        expect(find.text(t('画风预设', 'Style presets')), findsNothing);
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        Finder text(String id) => find.byKey(ValueKey('creative-$id'));
        await tap(find.text(t('新建', 'New')));
        expect(
          tester.widget<TextFormField>(text('text')).controller!.text,
          contains(r'${pose.instruction}'),
        );
        await tester.enterText(text('name'), 'Custom');
        await tester.enterText(text('text'), r'${pose.other}');
        await tap(find.text(t('保存并启用', 'Save & activate')));
        expect(
          find.textContaining(t('占位符无效', 'Invalid or unclosed')),
          findsOneWidget,
        );
        await tester.enterText(text('text'), 'Pose: xyz.');
        await tester.pumpAndSettle();
        expect(
          find.textContaining(t('占位符无效', 'Invalid or unclosed')),
          findsNothing,
        );
        final controller = tester
            .widget<TextFormField>(text('text'))
            .controller!;
        controller.selection = const TextSelection(
          baseOffset: 6,
          extentOffset: 9,
        );
        await tap(text('insert'));
        expect(find.byType(BottomSheet), findsOneWidget);
        await tap(find.widgetWithText(ActionChip, r'${pose.image}'));
        expect(controller.text, r'Pose: ${pose.image}.');
        expect(controller.selection.baseOffset, controller.text.length - 1);
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(
          find.text(t('保存并启用', 'Save & activate')).hitTestable(),
          findsOneWidget,
        );
        await tester.runAsync(
          () => tester.tap(find.text(t('保存并启用', 'Save & activate'))),
        );
        await loaded();
        expect(
          (await tester.runAsync(() => CreativeSettings.load(store)))!
              .current
              .name,
          'Custom',
        );
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        await tester.enterText(text('name'), 'Unsaved');
        await tester.pump();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tap(find.text(t('取消', 'Cancel')));
        expect(
          tester.widget<TextFormField>(text('name')).controller!.text,
          'Unsaved',
        );
        await tap(text('switch'));
        await tap(find.text('按参考图创作'));
        await tap(find.text(t('取消', 'Cancel')));
        expect(
          tester.widget<TextFormField>(text('name')).controller!.text,
          'Unsaved',
        );
        await tap(find.byType(BackButton));
        await tap(find.text(t('放弃', 'Discard')));
        expect(find.text('Settings home'), findsOneWidget);
        nav.currentState!.pushNamed('/styles');
        await tester.pump();
        await loaded();
        expect(find.text(t('画风预设', 'Style presets')), findsOneWidget);
        expect(find.text(t('提示词模板', 'Prompt templates')), findsNothing);
        expect(text('insert'), findsNothing);
        await tap(text('switch'));
        await tap(find.text('复古胶片写真'));
        expect(
          tester.widget<TextFormField>(text('name')).controller!.text,
          '复古胶片写真',
        );
        await tester.enterText(text('text'), '');
        await tester.pump();
        await tap(text('save'));
        expect(find.text(t('请输入内容', 'Enter text')), findsOneWidget);
        await tester.enterText(text('text'), 'New description');
        await tester.pumpAndSettle();
        expect(find.text(t('请输入内容', 'Enter text')), findsNothing);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tap(find.text(t('取消', 'Cancel')));
        await tester.runAsync(() => tester.tap(text('save')));
        await loaded();
        expect(
          (await tester.runAsync(() => CreativeSettings.load(store)))!.styles
              .firstWhere((entry) => entry.id == 'film')
              .text,
          'New description',
        );
        tester.view.physicalSize = const Size(1024, 760);
        await tester.pumpAndSettle();
        expect(find.byType(VerticalDivider), findsNothing);
        expect(find.text(t('提示词模板', 'Prompt templates')), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Settings home'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
