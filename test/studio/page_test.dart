import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:iris_mobile/providers/providers.dart';
import 'package:iris_mobile/studio/studio.dart';
import 'package:material_ui/material_ui.dart';

// WidgetTester advances a fake clock. Keep disk work out of that zone: the
// coordinator suite independently exercises the identical API against SQLite.
class _WidgetStore extends ChangeNotifier implements IrisStore {
  final _rows = <String, Map<String, RecordMap>>{};
  @override
  Iterable<String> get buckets => _rows.keys;
  @override
  List<RecordMap> all(String bucket) => _rows[bucket]?.values.toList() ?? [];
  @override
  RecordMap? get(String bucket, String id) => _rows[bucket]?[id];
  @override
  Future<void> put(String bucket, String id, RecordMap record) =>
      batch([StoreChange.put(bucket, id, record)]);
  @override
  Future<void> remove(String bucket, String id) =>
      batch([StoreChange.remove(bucket, id)]);
  @override
  Future<void> batch(List<StoreChange> changes) async {
    for (final change in changes) {
      final bucket = _rows.putIfAbsent(change.bucket, () => {});
      final value = change.value;
      if (value == null) {
        bucket.remove(change.id);
      } else {
        bucket[change.id] = {...value, 'id': change.id};
      }
    }
    notifyListeners();
  }

  @override
  Future<void> close() async {
    dispose();
  }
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
    store = _WidgetStore();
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
    bool dark = false,
  }) async {
    t.view.physicalSize = Size(width, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: StudioPage(controller: c),
      ),
    );
    await _frames(t);
  }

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
      await t.ensureVisible(find.byKey(const ValueKey('studio-options')));
      await t.tap(find.byKey(const ValueKey('studio-options')));
      await _frames(t);
      expect(find.text('Provider one'), findsOneWidget);
      expect(find.text('Provider two'), findsOneWidget);
      await t.tap(find.text('Label two · paint'));
      await t.pump();
      await t.binding.handlePopRoute();
      await _frames(t);
      expect(find.text('Discard setting changes?'), findsOneWidget);
      await t.tap(find.text('Discard changes'));
      await _frames(t);
      expect(c.settings['providerId'], 'one');
      expect(t.takeException(), isNull);
    },
  );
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
      await t.ensureVisible(find.text('Retry this item'));
      await t.tap(find.text('Retry this item'));
      await _frames(t);
      expect(find.textContaining('second charge'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await _frames(t);
      expect(store.get('items', 'i')!['status'], 'uncertain');
      final more = find.text('Read more');
      await t.ensureVisible(more);
      await t.tap(more);
      await _frames(t);
      expect(find.text('Collapse'), findsOneWidget);
      expect(c.batches.single['prompt'], prompt);
      expect(t.takeException(), isNull);
    },
  );
}
