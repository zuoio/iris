import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/l10n/strings.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';
import 'package:material_ui/material_ui.dart';

import '../library/generated_image.dart';

// These tests cover the composer boundary. Picker ownership, imports and storage
// transactions are exercised separately by the controller and media suites.
class _EmptyStore extends ChangeNotifier implements IrisStore {
  @override
  RecordMap? get(String bucket, String id) => null;
  @override
  List<RecordMap> all(String bucket) => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Media extends MediaLibrary {
  _Media(super.store, super.root);
  @override
  Future<File> thumbnail(String path) async => resolve(path);
}

class _Controller extends StudioController {
  _Controller(super.store, super.providers, super.library);
  @override
  List<StudioRow> references = [];
  bool locked = false;
  @override
  bool busy(String id) => locked;
  @override
  String get prompt => 'Keep this prompt';
  @override
  Future<void> removeRef(int index) async {
    references = [...references]..removeAt(index);
    notifyListeners();
  }

  @override
  Future<void> moveRef(int from, int to) async {
    references = [...references];
    references.insert(to, references.removeAt(from));
    notifyListeners();
  }

  int pickerRequests = 0;
  @override
  Future<String> beginPicker() async {
    // Stop before the native picker. The widget owns dispatch, not file import.
    pickerRequests++;
    throw const StudioError('picker');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late IrisStore store;
  late MediaLibrary media;
  late _Controller c;
  late File source;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('iris-reference-strip-');
    store = _EmptyStore();
    media = _Media(store, dir);
    c = _Controller(store, ProviderService(store), media);
    source = media.resolve('references/sample.png');
    await source.parent.create();
    await source.writeAsBytes(png());
  });
  tearDown(() async {
    c.dispose();
    store.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> mount(
    WidgetTester t,
    List<StudioRow> refs, {
    bool locked = false,
    double width = 390,
    bool chinese = false,
  }) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    c.references = refs;
    c.locked = locked;
    c.checkedPicker = true;
    await t.pumpWidget(
      MaterialApp(
        theme: chinese ? ThemeData.dark() : ThemeData.light(),
        locale: Locale(chinese ? 'zh' : 'en'),
        supportedLocales: Strings.supportedLocales,
        localizationsDelegates: [
          ...GlobalMaterialLocalizations.delegates,
          Strings.delegate,
        ],
        home: StudioPage(controller: c),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<List<StudioRow>> seed(WidgetTester t, int count) async =>
      (await t.runAsync(() async {
        final rows = <StudioRow>[];
        for (var i = 0; i < count; i++) {
          final path = 'references/ref$i.png';
          await source.copy(media.resolve(path).path);
          rows.add({'path': path, 'width': 80, 'height': 40});
        }
        return rows;
      }))!;

  Future<void> tapAndWait(
    WidgetTester t,
    Finder target,
    bool Function() done,
  ) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
    expect(done(), isTrue);
  }

  testWidgets(
    'square covers scroll at four; center previews, corner removes, add opens picker',
    (t) async {
      final refs = await seed(t, 4);
      await mount(t, refs, width: 320);
      final first = find.byTooltip('Preview reference 1');
      final last = find.byTooltip('Preview reference 4');
      expect(t.getSize(first), const Size.square(80));
      expect(t.getCenter(last).dy, t.getCenter(first).dy);
      final image = find.descendant(of: first, matching: find.byType(Image));
      expect(t.getSize(image), t.getSize(first));
      expect(t.widget<Image>(image).fit, BoxFit.cover);
      final remove = find.byTooltip('Remove reference 1');
      expect(t.getSize(remove).width, greaterThanOrEqualTo(44));
      expect(t.getTopRight(remove), t.getTopRight(first));
      await t.tapAt(t.getCenter(first));
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(c.references, hasLength(4));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('Remove reference 4').hitTestable(), findsNothing);
      final add = find.byTooltip('Add another reference');
      expect(add, findsNothing);
      await tapAndWait(
        t,
        find.byTooltip('Remove reference 4'),
        () => c.references.length == 3,
      );
      final kept = refs.take(3).map((r) => r['path']).toList();
      expect(c.references.map((r) => r['path']), kept);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(t.getSize(add), t.getSize(first));
      await tapAndWait(t, add, () => c.pickerRequests == 1);
      expect(c.references.map((r) => r['path']), kept);
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('studio-prompt')))
            .controller!
            .text,
        'Keep this prompt',
      );
      expect(add, findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('long press reorders duplicate references without editing text', (
    t,
  ) async {
    final refs = await seed(t, 2);
    await mount(t, [refs.first, refs.last, refs.first]);
    final first = find.byTooltip('Preview reference 1');
    final drag = await t.startGesture(t.getCenter(first));
    await t.pump(const Duration(milliseconds: 650));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(11, 0));
      await t.pump(const Duration(milliseconds: 25));
    }
    await t.pump(const Duration(milliseconds: 300));
    await drag.up();
    await t.pumpAndSettle();
    expect(c.references, [refs.last, refs.first, refs.first]);
    expect(find.text('Keep this prompt'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.byTooltip('Add another reference'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'busy conversation keeps Chinese dark composer editable and preserves preview gestures',
    (t) async {
      final refs = await seed(t, 2);
      await mount(t, refs, chinese: true, locked: true);
      expect(find.byTooltip('移除参考图 1'), findsOneWidget);
      expect(find.byTooltip('追加参考图'), findsOneWidget);
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('studio-prompt')))
            .enabled,
        isTrue,
      );
      await t.tap(find.byTooltip('预览参考图 2'));
      await t.pumpAndSettle();
      final viewer = find.byType(InteractiveViewer);
      final image = t.widget<Image>(
        find.descendant(of: viewer, matching: find.byType(Image)),
      );
      expect(
        (image.image as FileImage).file.path,
        media.resolve(refs[1]['path']).path,
      );
      final transform = find
          .descendant(of: viewer, matching: find.byType(Transform))
          .first;
      final center = t.getCenter(viewer);
      final left = await t.startGesture(center - const Offset(24, 0));
      final right = await t.startGesture(center + const Offset(24, 0));
      for (var i = 0; i < 4; i++) {
        await left.moveBy(const Offset(-16, 0));
        await right.moveBy(const Offset(16, 0));
        await t.pump();
      }
      expect(
        t.widget<Transform>(transform).transform.getMaxScaleOnAxis(),
        greaterThan(1),
      );
      await left.up();
      await right.up();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(viewer, findsNothing);
      expect(c.references, refs);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'malformed paths show a fallback and system back returns to the draft',
    (t) async {
      await mount(t, [
        {},
        {'path': 'references/../bad.png'},
      ]);
      for (final n in [1, 2]) {
        await t.tap(find.byTooltip('Preview reference $n'));
        await t.pumpAndSettle();
        expect(find.text('Image unavailable'), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      expect(c.references, hasLength(2));
      expect(t.takeException(), isNull);
    },
  );
}
