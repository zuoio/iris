import 'dart:io';

import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/core/theme.dart';
import 'package:iris_mobile/l10n/strings.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';
import 'package:material_ui/material_ui.dart';

import '../support/widget_store.dart';

// The conversation layout is driven by metadata; disk decoding is tested separately.
class _LayoutMedia extends MediaLibrary {
  _LayoutMedia(IrisStore store) : super(store, Directory.systemTemp);
  @override
  Future<File> thumbnail(String path) async =>
      throw const MediaException('无测试缩略图', 'No test thumbnail');
}

class _DiagnosticController extends StudioController {
  _DiagnosticController(super.store, super.providers, super.library);
  @override
  ProviderDiagnostic? diagnosticFor(String id) => id == 'card'
      ? const ProviderDiagnostic(422, 'unsupported aspect ratio')
      : null;
}

Future<void> _frames(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 100));
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late IrisStore store;
  late StudioController c;

  setUp(() async {
    store = WidgetStore();
    c = StudioController(
      store,
      ProviderService(store),
      MediaLibrary(store, Directory.systemTemp),
    );
    for (final id in ['one', 'two']) {
      await store.put('providers', id, {
        'name': 'Provider $id',
        'baseUrl': 'https://$id.invalid',
        'enabled': true,
        'models': ['paint'],
        'labels': {'paint': 'Label $id'},
      });
    }
    await c.initialize();
  });
  tearDown(() async {
    c.dispose();
    await store.close();
  });
  Future<void> mount(
    WidgetTester t, {
    double width = 390,
    double height = 844,
    bool dark = false,
    Locale locale = const Locale('en'),
  }) async {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: Strings.supportedLocales,
        localizationsDelegates: [
          ...GlobalMaterialLocalizations.delegates,
          Strings.delegate,
        ],
        theme: irisTheme(dark ? Brightness.dark : Brightness.light),
        home: StudioPage(controller: c),
      ),
    );
    await _frames(t);
  }

  testWidgets(
    'composer actions share a rounded rectangle and keep their touch targets',
    (t) async {
      await mount(t, width: 320);
      for (final name in [
        'Add references (0/4)',
        'Reset input',
        'Generate 1',
      ]) {
        final tooltip = find.byTooltip(name);
        final action = find
            .ancestor(of: tooltip, matching: find.byType(IconButton))
            .first;
        final style = t.widget<IconButton>(action).style!;
        final shape = style.shape!.resolve({}) as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(12));
        expect(t.getSize(action).width, greaterThan(t.getSize(action).height));
        expect(t.getSize(action).height, greaterThanOrEqualTo(44));
      }
    },
  );
  testWidgets('prompt grows from four to eight lines and then scrolls', (
    t,
  ) async {
    await mount(t);
    final field = find.byKey(const ValueKey('studio-prompt'));
    expect(t.widget<TextField>(field).minLines, 4);
    expect(t.widget<TextField>(field).maxLines, 8);
    final initial = t.getSize(field).height;
    Future<void> lines(int n) async {
      await t.enterText(field, List.filled(n, 'line').join('\n'));
      await _frames(t);
    }

    await lines(4);
    expect(t.getSize(field).height, initial);
    await lines(8);
    final cap = t.getSize(field).height;
    expect(cap, greaterThan(initial));
    await lines(10);
    expect(t.getSize(field).height, cap);
    final inner = t.state<ScrollableState>(
      find.descendant(of: field, matching: find.byType(Scrollable)),
    );
    expect(inner.position.maxScrollExtent, greaterThan(0));
  });
  testWidgets(
    'the composer stays mounted above the keyboard on a short phone',
    (t) async {
      await mount(t, width: 320);
      final field = find.byKey(const ValueKey('studio-prompt'));
      final send = find.byKey(const ValueKey('studio-send'));
      final initial = t.getRect(field);
      await t.drag(find.byType(ListView).first, const Offset(0, -180));
      await _frames(t);
      expect(t.getRect(field), initial);
      final element = t.element(field),
          focus = t.widget<TextField>(field).focusNode!;
      await t.showKeyboard(field);
      await t.enterText(field, 'a warm paper study');
      t.view.viewInsets = const FakeViewPadding(bottom: 475);
      await _frames(t);
      expect(t.element(field), same(element));
      expect(focus.hasFocus, isTrue);
      expect(t.widget<TextField>(field).controller!.text, 'a warm paper study');
      expect(t.getBottomRight(send).dy, lessThanOrEqualTo(844 - 475));
      expect(send.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    '390px dark mode: grouped same-ID models, settings cancellation and explicit send',
    (t) async {
      c.dispose();
      c = StudioController(
        store,
        ProviderService(store),
        MediaLibrary(store, Directory.systemTemp),
      );
      await c.initialize();
      await mount(t, dark: true);
      final send = find.byKey(const ValueKey('studio-send'));
      expect(t.widget<IconButton>(send).onPressed, isNull);
      expect(find.byTooltip('Generate 1'), findsOneWidget);
      await t.ensureVisible(find.text('Cinematic scene'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cinematic scene'));
      await _frames(t);
      expect(c.prompt, contains('lakeside'));
      expect(c.history, isEmpty);
      Finder key(String id) => find.byKey(ValueKey(id));
      await t.tap(key('studio-model'));
      await t.pumpAndSettle();
      expect(find.text('Provider one'), findsOneWidget);
      expect(find.text('Provider two'), findsOneWidget);
      expect(key('studio-options-apply'), findsNothing);
      expect(
        t.widget<ListTile>(key('studio-model-one:paint')).selected,
        isTrue,
      );
      await t.tap(key('studio-model-two:paint'));
      await t.pumpAndSettle();
      expect(c.settings['providerId'], 'two');
      expect(c.settings['model'], 'paint');
      expect(find.text('Label two'), findsOneWidget);
      expect(c.history, isEmpty);
      final strip = find.byKey(const PageStorageKey('studio-parameter-strip'));
      final start = t.getTopLeft(key('studio-count')).dx;
      for (
        var i = 0;
        i < 5 && key('studio-count').hitTestable().evaluate().isEmpty;
        i++
      ) {
        await t.drag(strip, const Offset(-200, 0));
        await t.pumpAndSettle();
      }
      expect(t.getTopLeft(key('studio-count')).dx, lessThan(start));
      expect(key('studio-count').hitTestable(), findsOneWidget);
      await t.tap(key('studio-count'));
      await t.pumpAndSettle();
      expect(find.text('Provider one'), findsNothing);
      await t.tap(key('studio-option-count-3'));
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Discard setting changes?'), findsOneWidget);
      await t.tap(find.text('Discard changes'));
      await t.pumpAndSettle();
      expect(c.settings['count'], 1);
      await t.tap(key('studio-count'));
      await t.pumpAndSettle();
      await t.tap(key('studio-option-count-4'));
      await t.pumpAndSettle();
      await t.tap(key('studio-options-apply'));
      await t.pumpAndSettle();
      expect(c.settings['count'], 4);
      expect(c.settings['providerId'], 'two');
      expect(
        find.descendant(of: send, matching: find.byType(Text)),
        findsNothing,
      );
      expect(find.byTooltip('Generate 4'), findsOneWidget);
      expect(
        find.descendant(of: send, matching: find.byIcon(Icons.arrow_upward)),
        findsOneWidget,
      );
      expect(c.history, isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'unconfigured studio can adjust parameters without picking a model',
    (t) async {
      await store.remove('providers', 'one');
      await store.remove('providers', 'two');
      await mount(t);
      await t.tap(find.byKey(const ValueKey('studio-model')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('studio-model-configure')).hitTestable(),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      final quality = find.byKey(const ValueKey('studio-quality'));
      await t.ensureVisible(quality);
      await t.tap(quality);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('studio-option-quality-high')));
      await t.pumpAndSettle();
      final resolution = find.byKey(
        const ValueKey('studio-option-resolution-2k'),
      );
      await t.ensureVisible(resolution);
      await t.tap(resolution);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('studio-options-apply')));
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pumpAndSettle();
      expect(
        find.descendant(of: quality, matching: find.text('High')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('studio-resolution')),
          matching: find.text('2K'),
        ),
        findsOneWidget,
      );
      expect(c.settings['model'], isNull);
      expect(c.history, isEmpty);
    },
  );
  for (final dark in [false, true]) {
    testWidgets('ratio choices show geometry and legible colors (dark=$dark)', (
      t,
    ) async {
      await mount(t, dark: dark);
      final ratio = find.byKey(const ValueKey('studio-ratio'));
      await t.ensureVisible(ratio);
      await t.tap(ratio);
      await t.pumpAndSettle();
      Finder option(String value) =>
          find.byKey(ValueKey('studio-option-ratio-$value'));
      expect(find.text('Canvas settings'), findsOneWidget);
      expect(find.text('CANVAS'), findsOneWidget);
      expect(t.getTopLeft(option('16:9')).dy, t.getTopLeft(option('1:1')).dy);
      expect(
        t.getTopLeft(option('9:16')).dy,
        greaterThan(t.getTopLeft(option('1:1')).dy),
      );
      for (final value in studioRatios) {
        final button = t.widget<OutlinedButton>(option(value));
        final base = Theme.of(t.element(option(value)))
            .colorScheme
            .surfaceContainerLowest;
        final bg = Color.alphaBlend(
          button.style!.backgroundColor!.resolve({})!,
          base,
        );
        final label = find.descendant(
          of: option(value),
          matching: find.text(value),
        );
        final fg = DefaultTextStyle.of(t.element(label)).style.color!;
        final a = bg.computeLuminance(), b = fg.computeLuminance();
        expect(
          ((a > b ? a : b) + 0.05) / ((a > b ? b : a) + 0.05),
          greaterThanOrEqualTo(4.5),
        );
        final glyph = find.byKey(ValueKey('glyph-$value'));
        final size = t.getSize(glyph);
        final sides = value.split(':').map(int.parse).toList();
        expect(size.aspectRatio, closeTo(sides.first / sides.last, .015));
      }
      await t.tap(option('16:9'));
      await t.pumpAndSettle();
      expect(
        find.textContaining(
          '${studioSize('16:9', '1k').replaceFirst('x', ' × ')} px ·',
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('studio-options-apply')));
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pumpAndSettle();
      expect(c.settings['ratio'], '16:9');
      expect(
        find.descendant(of: ratio, matching: find.text('16:9')),
        findsOneWidget,
      );
    });
  }
  Future<void> seedPreviews(List<String> ids, {int? startedAt}) async {
    final session = c.activeId;
    await store.batch([
      StoreChange.put('sessions', session, {
        'title': 'Portrait study',
        'sequence': 1,
        'updatedAt': 1,
      }),
      StoreChange.put('batches', 'previews', {
        'sessionId': session,
        'sequence': 1,
        'createdAt': 1000,
        'prompt': 'Portrait study',
        'providerName': 'Archive',
        'model': 'paint',
        'ratio': '9:16',
        'size': '2160x3840',
        'resolution': '4k',
        'quality': 'auto',
      }),
      for (final (index, id) in ids.indexed)
        StoreChange.put('items', id, {
          'sessionId': session,
          'batchId': 'previews',
          'index': index,
          'status': startedAt == null ? 'queued' : 'sending',
          'startedAt': startedAt,
        }),
    ]);
  }

  Finder preview(String id) => find.byKey(ValueKey('generation-preview-$id'));
  for (final (language, label) in [('en', 'Developing'), ('zh', '正在显影')]) {
    testWidgets('320px: single developing preview ($language)', (t) async {
      const age = Duration(seconds: 37);
      final startedAt =
          DateTime.now().millisecondsSinceEpoch - age.inMilliseconds;
      await seedPreviews(['portrait'], startedAt: startedAt);
      await mount(t, width: 320, locale: Locale(language));

      expect(find.textContaining(label), findsOneWidget);
      expect(find.text('9:16 · 2160 × 3840'), findsOneWidget);
      final canvas = t.getRect(preview('portrait'));
      expect(canvas.size.aspectRatio, closeTo(9 / 16, .001));
      expect(canvas.left, greaterThanOrEqualTo(0));
      expect(canvas.right, lessThanOrEqualTo(320));

      // The stored attempt predates mounting; allow wall time spent rendering.
      final compact = RegExp(r'\b(\d+)s\b');
      final elapsed = find.textContaining(compact);
      expect(elapsed, findsOneWidget);
      final text = t.widget<Text>(elapsed);
      final match = compact.firstMatch(
        text.data ?? text.textSpan!.toPlainText(),
      );
      final maxAge =
          (DateTime.now().millisecondsSinceEpoch - startedAt) ~/ 1000;
      expect(
        int.parse(match!.group(1)!),
        inInclusiveRange(age.inSeconds, maxAge),
      );
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    '320px: one queued or failed item at a time, with vertical indicators and no queued timer',
    (t) async {
      await seedPreviews(['first', 'second', 'failed', 'complete']);
      await store.put('items', 'second', {
        ...store.get('items', 'second')!,
        'status': 'sending',
      });
      await store.put('items', 'complete', {
        ...store.get('items', 'complete')!,
        'status': 'success',
      });
      await store.put('images', 'complete', {'path': 'images/complete.png'});
      await store.put('items', 'failed', {
        ...store.get('items', 'failed')!,
        'status': 'failed',
      });
      await mount(t, width: 320);

      final firstDot = find.byKey(const ValueKey('batch-item-first'));
      final secondDot = find.byKey(const ValueKey('batch-item-second'));
      final failedDot = find.byKey(const ValueKey('batch-item-failed'));
      final completeDot = find.byKey(const ValueKey('batch-item-complete'));
      for (final (dot, color, active) in [
        (firstDot, const Color(0xffd9d2c6), true),
        (secondDot, const Color(0xfff2d98a), false),
        (failedDot, const Color(0xfff2a9ab), false),
        (completeDot, const Color(0xff9ed8b8), false),
      ]) {
        final icon = t.widget<IconButton>(dot).icon as Container;
        expect(icon.decoration != null, active);
        final circle = (icon.child! as SizedBox).child! as DecoratedBox;
        final paint = circle.decoration as BoxDecoration;
        expect(paint.shape, BoxShape.circle);
        expect(paint.color, color);
      }
      expect(t.getCenter(firstDot).dx, t.getCenter(secondDot).dx);
      final up = find.byKey(const ValueKey('batch-prev-previews'));
      final down = find.byKey(const ValueKey('batch-next-previews'));
      expect(t.getCenter(secondDot).dy - t.getCenter(firstDot).dy, 24);
      expect(t.getCenter(firstDot).dy - t.getCenter(up).dy, 29);
      expect(t.getCenter(down).dy - t.getCenter(completeDot).dy, 29);
      expect(t.getSize(firstDot).width, 44);
      expect(
        t.getTopLeft(firstDot).dx,
        greaterThanOrEqualTo(t.getTopRight(preview('first')).dx),
      );
      expect(find.text('Queued'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\b\d+\s*s\b')), findsNothing);
      expect(preview('second'), findsNothing);
      await t.ensureVisible(secondDot);
      await t.tap(secondDot);
      await _frames(t);
      expect(preview('first'), findsNothing);
      expect(preview('second'), findsOneWidget);
      expect(find.text('Developing'), findsOneWidget);
      await t.ensureVisible(failedDot);
      await t.tap(failedDot);
      await t.pumpAndSettle();
      expect(preview('second'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Regenerate'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final (state, action) in [
    ('failed', '重新生成'),
    ('saveFailed', '仅重试本地保存'),
    ('downloadFailed', '仅重试下载'),
    ('success', ''),
  ]) {
    testWidgets('320px: $state card shows only its applicable action', (
      t,
    ) async {
      await seedPreviews(['card']);
      await store.put('items', 'card', {
        ...store.get('items', 'card')!,
        'status': state,
      });
      await mount(
        t,
        width: 320,
        dark: state == 'saveFailed',
        locale: const Locale('zh'),
      );
      final card = find.byKey(const ValueKey('generation-status-card'));
      final bounds = t.getRect(card);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(320));
      expect(
        find.descendant(of: card, matching: find.textContaining('2160')),
        findsNothing,
      );
      if (action.isEmpty) {
        expect(find.text('这张作品已从作品库删除。'), findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.byType(OutlinedButton)),
          findsNothing,
        );
      } else {
        expect(
          find.descendant(
            of: card,
            matching: find.widgetWithText(OutlinedButton, action),
          ),
          findsOneWidget,
        );
        if (state != 'failed') expect(find.text('重新生成'), findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }
  for (final (width, dark) in [
    (320.0, false),
    (390.0, false),
    (390.0, true),
    (900.0, false),
  ]) {
    testWidgets(
      'response dialog at $width (dark=$dark) shows actual error without retrying',
      (t) async {
        c.dispose();
        c = _DiagnosticController(
          store,
          ProviderService(store),
          MediaLibrary(store, Directory.systemTemp),
        );
        await c.initialize();
        await seedPreviews(['card']);
        await store.put('items', 'card', {
          ...store.get('items', 'card')!,
          'status': 'failed',
          'error': 'upstreamRejected',
        });
        await mount(t, width: width, dark: dark);
        final details = find.widgetWithText(
          OutlinedButton,
          'View error details',
        );
        final retry = find.widgetWithText(OutlinedButton, 'Regenerate');
        expect(t.getCenter(details).dy, closeTo(t.getCenter(retry).dy, .01));
        expect(t.getRect(details).right, lessThan(t.getRect(retry).left));
        final row = find
            .ancestor(of: details, matching: find.byType(Row))
            .first;
        expect(
          (t.getRect(details).left + t.getRect(retry).right) / 2,
          closeTo(t.getCenter(row).dx, .01),
        );
        final style = t.widget<OutlinedButton>(details).style!;
        final colors = Theme.of(t.element(details)).colorScheme;
        expect(
          style.side!.resolve({})!.color,
          colors.error.withValues(alpha: .24),
        );
        expect(style.backgroundColor!.resolve({}), Colors.transparent);
        final ink = style.foregroundColor!.resolve({})!.computeLuminance();
        final paper = Color.alphaBlend(
          colors.error.withValues(alpha: .045),
          colors.surfaceContainerLow,
        ).computeLuminance();
        final contrast = ink > paper
            ? (ink + .05) / (paper + .05)
            : (paper + .05) / (ink + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
        expect(
          t.widget<OutlinedButton>(details).style!.shape!.resolve({}),
          isA<RoundedRectangleBorder>(),
        );
        await t.ensureVisible(details);
        await t.tap(details);
        await t.pumpAndSettle();
        expect(
          t.widget<SelectableText>(find.byType(SelectableText).last).data,
          'HTTP 422\n\nunsupported aspect ratio',
        );
        await t.tap(find.text('Close'));
        await t.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(store.get('items', 'card')!['status'], 'failed');
        expect(t.takeException(), isNull);
      },
    );
  }
  Finder batchTurn(String id) => find.byWidgetPredicate((w) {
    final key = w.key;
    return key is ValueKey && key.value == id;
  });

  testWidgets(
    '320px dark: actual ratio moves the actions and the batch rail stays beside the card',
    (t) async {
      c.dispose();
      c = StudioController(store, ProviderService(store), _LayoutMedia(store));
      await c.initialize();
      final session = c.activeId;
      await store.put('sessions', session, {
        'title': 'Study',
        'sequence': 1,
        'updatedAt': 1,
      });
      await store.put('batches', 'b', {
        'sessionId': session,
        'sequence': 1,
        'createdAt': 1000,
        'prompt': 'Short study',
        'providerName': 'Archive',
        'model': 'paint',
        'ratio': '16:9',
        'quality': 'auto',
      });
      Future<void> result(String id, int index, int w, int h) => store.batch([
        StoreChange.put('items', id, {
          'sessionId': session,
          'batchId': 'b',
          'index': index,
          'status': 'success',
        }),
        StoreChange.put('images', id, {
          'path': 'images/$id.png',
          'width': w,
          'height': h,
          'favorite': false,
        }),
      ]);
      await result('portrait', 0, 576, 1024);
      await mount(t, width: 320, dark: true);
      Finder key(String value) => find.byKey(ValueKey(value));
      Finder image(String id) => key('result-image-$id');
      Finder actions(String id) => key('result-actions-$id');
      final rowWidth = t.getSize(batchTurn('b')).width;
      const names = ['favorite', 'save', 'reference', 'copy'];
      void checkControls(String id, {required bool beside}) {
        final artwork = t.getRect(image(id)), bar = t.getRect(actions(id));
        final material = t.widget<Material>(
          find.ancestor(of: image(id), matching: find.byType(Material)).first,
        );
        expect(material.shape, isNull);
        expect(material.borderRadius, BorderRadius.circular(14));
        expect(material.clipBehavior, Clip.antiAlias);
        final decoration =
            t.widget<DecoratedBox>(actions(id)).decoration as BoxDecoration;
        if (beside) {
          expect(bar.left, closeTo(artwork.right, .01));
          expect(bar.height, closeTo(artwork.height, .01));
          expect(decoration.border, isNull);
        } else {
          expect(bar.top, artwork.bottom);
          expect(bar.width, artwork.width);
          final border = decoration.border! as Border;
          expect(border.top, BorderSide.none);
          expect(border.left, BorderSide.none);
          expect(border.right, BorderSide.none);
          expect(border.bottom.style, BorderStyle.solid);
        }
        final buttons = [
          for (final name in names) t.getRect(key('result-$name-$id')),
        ];
        for (final button in buttons) {
          expect(button.size, const Size.square(44));
          if (beside) {
            expect(button.center.dx, closeTo(bar.center.dx, .01));
          } else {
            expect(button.center.dy, closeTo(bar.center.dy, .01));
          }
        }
        final center = buttons.last.expandToInclude(buttons.first).center;
        expect(center.dx, closeTo(bar.center.dx, .01));
        expect(center.dy, closeTo(bar.center.dy, .01));
      }

      final single = t.getSize(image('portrait'));
      expect(single.aspectRatio, closeTo(9 / 16, .001));
      expect(single.height, lessThan(400));
      expect(single.width, lessThan(rowWidth));
      expect(key('batch-rail-b'), findsNothing);
      checkControls('portrait', beside: true);
      expect(find.text('Archive · paint'), findsOneWidget);
      expect(find.text('9:16 · 576 × 1024 px'), findsOneWidget);
      final favorite = key('result-favorite-portrait');
      await t.ensureVisible(favorite);
      await t.pump();
      await t.tap(favorite.hitTestable());
      await _frames(t);
      expect(store.get('images', 'portrait')!['favorite'], true);

      await result('portrait34', 1, 600, 800);
      await result('wide', 2, 1600, 900);
      await result('wide43', 3, 1200, 900);
      await _frames(t);
      final nav = key('batch-rail-b');
      final navBounds = t.getRect(nav);
      expect(
        navBounds.left,
        closeTo(t.getRect(actions('portrait')).right + 6, .01),
      );
      expect(
        navBounds.right,
        lessThanOrEqualTo(t.getRect(batchTurn('b')).right),
      );
      final lane = rowWidth - navBounds.width - 6;
      for (final (id, ratio, beside) in [
        ('portrait34', 3 / 4, true),
        ('wide', 16 / 9, false),
        ('wide43', 4 / 3, false),
      ]) {
        final indicator = key('batch-item-$id');
        await Scrollable.ensureVisible(t.element(indicator), alignment: .5);
        await t.pump();
        await t.tap(indicator.hitTestable());
        await t.pumpAndSettle();
        final box = t.getSize(image(id));
        expect(box.aspectRatio, closeTo(ratio, .001));
        final cardEdge = beside
            ? t.getRect(actions(id)).right
            : t.getRect(image(id)).right;
        expect(t.getRect(nav).left, closeTo(cardEdge + 6, .01));
        expect(
          t.getRect(nav).right,
          lessThanOrEqualTo(t.getRect(batchTurn('b')).right),
        );
        expect(image('portrait'), findsNothing);
        if (beside) {
          expect(box.width, lessThan(lane));
          expect(box.height, lessThan(400));
        } else {
          expect(box.width, lane);
        }
        checkControls(id, beside: beside);
      }
      expect(t.takeException(), isNull);
    },
  );
  Future<void> seedBatch(List<String> ids) async {
    c.dispose();
    c = StudioController(store, ProviderService(store), _LayoutMedia(store));
    await c.initialize();
    await seedPreviews(ids);
  }

  Future<void> completeResult(String id, {int width = 360, int height = 960}) =>
      store.batch([
        StoreChange.put('items', id, {
          ...store.get('items', id)!,
          'status': 'success',
        }),
        StoreChange.put('images', id, {
          'path': 'images/$id.png',
          'width': width,
          'height': height,
          'favorite': false,
        }),
      ]);

  testWidgets(
    '390px: tall preview and its matching portrait share a capped size',
    (t) async {
      await seedBatch(['first']);
      await mount(t, width: 390);
      final queued = t.getSize(preview('first'));
      expect(queued.height, lessThan(400));
      expect(queued.aspectRatio, closeTo(9 / 16, .001));
      await completeResult('first', width: 576, height: 1024);
      await _frames(t);
      expect(
        t.getSize(find.byKey(const ValueKey('result-image-first'))),
        queued,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'short window puts portrait actions below without growing the preview',
    (t) async {
      await seedBatch(['first']);
      await completeResult('first', width: 576, height: 1024);
      await mount(t, width: 320, height: 380);
      final artwork = find.byKey(const ValueKey('result-image-first'));
      final feed = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      t.state<ScrollableState>(feed).position.jumpTo(0);
      await _frames(t);
      await t.scrollUntilVisible(artwork, 55, scrollable: feed);
      await t.pump();
      final image = t.getRect(artwork);
      final bar = t.getRect(find.byKey(const ValueKey('result-actions-first')));
      expect(image.height, lessThan(180));
      expect(image.size.aspectRatio, closeTo(9 / 16, .001));
      expect(bar.top, image.bottom);
      expect(bar.center.dx, image.center.dx);
      expect(t.takeException(), isNull);
    },
  );

  for (final (width, requestedSize, resultW, resultH) in [
    (320.0, '2160x3840', 576, 1024),
    (390.0, '3840x2160', 1600, 900),
    (390.0, '2160x3840', 1600, 900),
  ]) {
    testWidgets(
      '$width: failure matches the request and then the returned $resultW×$resultH card',
      (t) async {
        await seedBatch(['card', 'peer']);
        await store.put('batches', 'previews', {
          ...store.get('batches', 'previews')!,
          'size': requestedSize,
        });
        await mount(t, width: width);
        final waiting = t.getSize(preview('card'));
        final rail = find.byKey(const ValueKey('batch-rail-previews'));
        expect(
          t.getRect(rail).left,
          closeTo(t.getRect(preview('card')).right + 6, .01),
        );
        await store.put('items', 'card', {
          ...store.get('items', 'card')!,
          'status': 'failed',
        });
        await _frames(t);
        final failure = find.byKey(const ValueKey('generation-status-card'));
        final before = t.getSize(failure);
        final portrait = requestedSize == '2160x3840';
        expect(before.width, closeTo(waiting.width + (portrait ? 48 : 0), .01));
        expect(
          before.height,
          closeTo(waiting.height + (portrait ? 0 : 48), .01),
        );
        final beforeRail = t.getRect(rail);
        expect(beforeRail.left, closeTo(t.getRect(failure).right + 6, .01));

        await completeResult('peer', width: resultW, height: resultH);
        await _frames(t);
        final estimated = t.getSize(failure);
        final failureRail = t.getRect(rail);
        expect(failureRail.left, closeTo(t.getRect(failure).right + 6, .01));
        if (width == 390 && portrait && resultW > resultH) {
          expect(failureRail.left, greaterThan(beforeRail.left));
        }
        final peer = find.byKey(const ValueKey('batch-item-peer'));
        await Scrollable.ensureVisible(t.element(peer), alignment: .5);
        await t.pump();
        await t.tap(peer.hitTestable());
        await t.pumpAndSettle();
        final card = find.byKey(const ValueKey('result-peer'));
        expect(t.getSize(card), estimated);
        expect(t.getRect(rail).left, closeTo(t.getRect(card).right + 6, .01));
        expect(t.getRect(rail).left, failureRail.left);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'details remain reachable inside an unusually short failure card',
    (t) async {
      c.dispose();
      c = _DiagnosticController(
        store,
        ProviderService(store),
        _LayoutMedia(store),
      );
      await c.initialize();
      await seedPreviews(['card', 'peer']);
      await completeResult('peer', width: 1600, height: 160);
      await store.put('items', 'card', {
        ...store.get('items', 'card')!,
        'status': 'failed',
      });
      await mount(t, width: 320);
      final card = find.byKey(const ValueKey('generation-status-card'));
      final details = find.widgetWithText(OutlinedButton, 'View error details');
      expect(t.getSize(card).height, lessThan(80));
      expect(details.hitTestable(), findsNothing);
      await t.ensureVisible(details);
      await t.pump();
      await t.tap(details.hitTestable());
      await t.pumpAndSettle();
      expect(find.text('Provider response'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  Finder resultKey(String name, String id) =>
      find.byKey(ValueKey('result-$name-$id'), skipOffstage: false);
  Finder pageButton(String direction) =>
      find.byKey(ValueKey('batch-$direction-previews'));

  void expectPage(String current, List<String> ids) {
    for (final id in ids) {
      final rail = resultKey('actions', id);
      final count = id == current ? findsOneWidget : findsNothing;
      expect(resultKey('image', id), count);
      expect(rail, count);
      for (final action in ['favorite', 'save', 'reference', 'copy']) {
        final button = resultKey(action, id);
        if (id == current) {
          expect(find.descendant(of: rail, matching: button), findsOneWidget);
        } else {
          expect(button, findsNothing);
        }
      }
    }
    expect(
      find.descendant(
        of: resultKey('image', current),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsNothing,
    );
  }

  Future<void> pageByButton(WidgetTester t, String direction) async {
    await t.ensureVisible(pageButton(direction));
    await t.pump();
    final button = pageButton(direction).hitTestable();
    expect(button, findsOneWidget);
    await t.tap(button);
    await t.pumpAndSettle();
  }

  testWidgets(
    'batch image stays still during and after half and full horizontal drags',
    (t) async {
      const ids = ['first', 'second'];
      await seedBatch(ids);
      for (final id in ids) {
        await completeResult(id, width: 1600, height: 900);
      }
      await mount(t);
      final image = resultKey('image', 'first');
      await t.ensureVisible(image);
      expect(image.hitTestable(), findsOneWidget);
      final batch = batchTurn('previews');
      expect(batch, findsOneWidget);
      final horizontal = find.byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            axisDirectionToAxis(w.axisDirection) == Axis.horizontal,
        skipOffstage: false,
      );
      expect(
        find.descendant(of: batch, matching: horizontal, skipOffstage: false),
        findsNothing,
      );
      final rect = t.getRect(image);
      final start = rect.centerRight - const Offset(4, 0);
      for (final fraction in [.5, 1.0]) {
        final gesture = await t.startGesture(start);
        final distance = (rect.width - 8) * fraction;
        for (var i = 0; i < 2; i++) {
          await gesture.moveBy(Offset(-distance / 2, 0));
          await t.pump();
        }
        expectPage('first', ids);
        expect(t.getRect(image), rect);
        await gesture.up();
        await t.pumpAndSettle();
        expectPage('first', ids);
        expect(t.getRect(image), rect);
      }
    },
  );

  testWidgets(
    'paging buttons mount only the current result and stop at both ends',
    (t) async {
      const ids = ['first', 'second', 'third'];
      await seedBatch(ids);
      for (final id in ids) {
        await completeResult(id);
      }
      await mount(t, width: 320);
      void check(String id, {required bool prev, required bool next}) {
        expectPage(id, ids);
        for (final (direction, enabled) in [('prev', prev), ('next', next)]) {
          final button = t.widget(pageButton(direction));
          final onPressed = switch (button) {
            IconButton b => b.onPressed,
            ButtonStyleButton b => b.onPressed,
            _ => fail('Expected a paging button for $direction'),
          };
          expect(onPressed != null, enabled, reason: '$direction on $id');
        }
      }

      check('first', prev: false, next: true);
      await pageByButton(t, 'next');
      check('second', prev: true, next: true);
      final favorite = resultKey('favorite', 'second');
      await t.ensureVisible(favorite);
      await t.tap(favorite.hitTestable());
      await _frames(t);
      for (final id in ids) {
        expect(store.get('images', id)!['favorite'], id == 'second');
      }
      await pageByButton(t, 'next');
      check('third', prev: true, next: false);
      await pageByButton(t, 'prev');
      check('second', prev: true, next: true);
      await pageByButton(t, 'prev');
      check('first', prev: false, next: true);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('390px wide and square cards fill the same batch lane', (
    t,
  ) async {
    const ids = ['first', 'second'];
    await seedBatch(['first']);
    await completeResult('first', width: 1600, height: 900);
    await mount(t);
    final single = t.getSize(resultKey('image', 'first'));
    expect(single.aspectRatio, closeTo(16 / 9, .001));
    await store.put('items', 'second', {
      ...store.get('items', 'first')!,
      'index': 1,
    });
    await completeResult('second', width: 1024, height: 1024);
    await _frames(t);
    expectPage('first', ids);
    final firstBatchSize = t.getSize(resultKey('image', 'first'));
    expect(firstBatchSize.aspectRatio, closeTo(single.aspectRatio, .001));
    expect(firstBatchSize.width, lessThan(single.width));
    await pageByButton(t, 'next');
    expectPage('second', ids);
    final square = t.getSize(resultKey('image', 'second'));
    expect(square.width, firstBatchSize.width);
    expect(square.aspectRatio, 1);
    expect(resultKey('image', 'second').hitTestable(), findsOneWidget);
    await pageByButton(t, 'prev');
    expectPage('first', ids);
    expect(t.takeException(), isNull);
  });

  testWidgets('a late success before the selection keeps the selected ID', (
    t,
  ) async {
    const ids = ['first', 'late', 'last'];
    await seedBatch(ids);
    await completeResult('first');
    await completeResult('last');
    await mount(t);
    expect(preview('late'), findsNothing);
    final last = find.byKey(const ValueKey('batch-item-last'));
    await Scrollable.ensureVisible(t.element(last), alignment: .5);
    await t.pump();
    expect(last.hitTestable(), findsOneWidget);
    await t.tap(last);
    await t.pumpAndSettle();
    expectPage('last', ['first', 'last']);
    await completeResult('late');
    await t.pumpAndSettle();
    expect(preview('late'), findsNothing);
    expectPage('last', ids);
    expect(resultKey('image', 'last').hitTestable(), findsOneWidget);
    await pageByButton(t, 'prev');
    expectPage('late', ids);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'wide layout: uncertain reply asks before retry, cancelling never dispatches',
    (t) async {
      final id = c.activeId;
      final prompt = 'A repeated detail. ' * 40;
      await store.batch([
        StoreChange.put('sessions', id, {
          'title': 'Study',
          'sequence': 1,
          'updatedAt': 10,
        }),
        StoreChange.put('batches', 'b', {
          'sessionId': id,
          'sequence': 1,
          'prompt': prompt,
          'references': [],
          'providerName': 'Past name',
          'providerId': 'one',
          'model': 'paint',
          'ratio': '1:1',
          'size': '1024x1024',
          'quality': 'auto',
          'resolution': '1k',
        }),
        StoreChange.put('items', 'i', {
          'sessionId': id,
          'batchId': 'b',
          'index': 0,
          'status': 'uncertain',
          'error': 'interrupted',
          'startedAt': 1,
        }),
      ]);
      await mount(t, width: 1024);
      final regenerate = find.widgetWithText(OutlinedButton, 'Regenerate');
      await Scrollable.ensureVisible(t.element(regenerate), alignment: .5);
      await t.pump();
      await t.tap(regenerate.hitTestable());
      await _frames(t);
      expect(find.textContaining('second charge'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await _frames(t);
      expect(store.get('items', 'i')!['status'], 'uncertain');
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final copy = find.text('Copy');
      await Scrollable.ensureVisible(t.element(copy), alignment: .5);
      await t.pump();
      await t.tap(copy.hitTestable());
      await _frames(t);
      expect(copied, prompt);
      final more = find.text('Read more');
      await Scrollable.ensureVisible(t.element(more), alignment: .5);
      await t.pump();
      await t.tap(more.hitTestable());
      await _frames(t);
      expect(find.text('Collapse'), findsOneWidget);
      expect(c.batches.single['prompt'], prompt);
      final reuse = find.text('Reuse prompt');
      await Scrollable.ensureVisible(t.element(reuse), alignment: .5);
      await t.pump();
      await t.tap(reuse.hitTestable());
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await _frames(t);
      expect(c.prompt, prompt);
      expect(c.items('b'), hasLength(1));
      expect(t.takeException(), isNull);
    },
  );
}
