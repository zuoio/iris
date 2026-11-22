import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:material_ui/material_ui.dart';

import 'generated_image.dart';

// Exercise Flutter interactions without making the fake widget clock wait on
// engine decodes, SQLite or directory enumeration. Real I/O is tested separately.
class _Store extends ChangeNotifier implements IrisStore {
  final rows = <String, MediaRecord>{};
  @override
  List<MediaRecord> all(String bucket) =>
      bucket == 'images' ? rows.values.toList() : [];
  @override
  MediaRecord? get(String bucket, String id) =>
      bucket == 'images' ? rows[id] : null;
  @override
  Future<void> batch(List<StoreChange> changes) async {
    for (final change in changes) {
      if (change.value == null) {
        rows.remove(change.id);
      } else {
        rows[change.id] = change.value!;
      }
    }
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Library extends MediaLibrary {
  _Library(super.store, super.root);
  @override
  Future<File> thumbnail(String path) => SynchronousFuture(resolve(path));
  @override
  Future<MediaRecord> artworkReference(String id) => SynchronousFuture({
    'path': 'images/$id.png',
    'mime': 'image/png',
    'width': 12,
    'height': 6,
  });
  @override
  Future<void> deleteArtworks(Iterable<String> ids) =>
      store.batch([for (final id in ids) StoreChange.remove('images', id)]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late IrisStore store;
  late Directory dir;
  late MediaLibrary media;
  MediaRecord? used;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('iris-gallery-');
    final data = _Store();
    store = data;
    media = _Library(store, dir);
    used = null;
    for (final (id, model, provider, ratio, time) in [
      ('a', 'ink', 'North Press', '2:1', 5),
      ('b', 'chalk', 'South Press', '1:1', 9),
    ]) {
      final path = 'images/$id.png', h = id == 'a' ? 6 : 12;
      final f = media.resolve(path);
      await f.parent.create(recursive: true);
      await f.writeAsBytes(png(width: 12, height: h));
      data.rows[id] = {
        'id': id,
        'path': path,
        'providerName': provider,
        'model': model,
        'ratio': ratio,
        'createdAt': time,
        'width': 12,
        'height': h,
        'prompt': 'Study $id',
        'favorite': id == 'a',
        'references': [],
      };
    }
  });
  tearDown(() async {
    store.dispose();
    await dir.delete(recursive: true);
  });
  Future<void> mount(
    WidgetTester t, {
    double width = 390,
    bool dark = false,
  }) async {
    await t.binding.setSurfaceSize(Size(width, 770));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: LibraryPage(
          library: media,
          onUseReference: (r) async {
            used = r;
          },
        ),
      ),
    );
  }

  Finder tile(String id) => find.byKey(ValueKey(id));
  testWidgets('390px: combine search/favorites/sort, clear empty search', (
    t,
  ) async {
    await mount(t, dark: true);
    // Thumbnails keep their stored aspect ratio instead of occupying square cells.
    final frame = t.getSize(tile('a'));
    expect(frame.aspectRatio, closeTo(2, .01));
    expect(t.getCenter(tile('b')).dx, lessThan(t.getCenter(tile('a')).dx));
    expect(find.text('Newest first'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('library-sort')));
    await t.pumpAndSettle();
    await t.tap(
      find.widgetWithText(CheckedPopupMenuItem<bool>, 'Oldest first'),
    );
    await t.pumpAndSettle();
    expect(find.text('Oldest first'), findsOneWidget);
    expect(t.getCenter(tile('a')).dx, lessThan(t.getCenter(tile('b')).dx));
    for (final term in ['north', 'INK', '2:1', 'study a']) {
      await t.enterText(find.byType(TextField), term);
      await t.pump();
      expect(tile('a'), findsOneWidget);
      expect(tile('b'), findsNothing);
    }
    await t.tap(find.text('Favorites only'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'south');
    await t.pump();
    expect(find.text('No matching artworks'), findsOneWidget);
    await t.tap(find.text('Clear filters'));
    await t.pump();
    expect(tile('a'), findsOneWidget);
    expect(tile('b'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('long press and cancel preserve the search, favorites and sort', (
    t,
  ) async {
    await mount(t, dark: true);
    await t.tap(find.text('Favorites only'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('library-sort')));
    await t.pumpAndSettle();
    await t.tap(
      find.widgetWithText(CheckedPopupMenuItem<bool>, 'Oldest first'),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'north');
    await t.pump();
    await t.longPress(tile('a'));
    await t.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.byTooltip('Exit selection'));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      'north',
    );
    expect(find.text('Oldest first'), findsOneWidget);
    await t.enterText(find.byType(TextField), '');
    await t.pump();
    expect(tile('a'), findsOneWidget);
    expect(tile('b'), findsNothing);
  });
  testWidgets(
    'selection toolbar stays put and exiting restores the browse position',
    (t) async {
      final db = store as _Store, template = db.rows['b']!;
      for (var i = 0; i < 40; i++) {
        db.rows['copy$i'] = {...template, 'id': 'copy$i', 'createdAt': 100 + i};
      }
      await mount(t);
      final grid = find.byType(CustomScrollView);
      await t.drag(grid, const Offset(0, -480));
      await t.pumpAndSettle();
      double offset() => t.widget<CustomScrollView>(grid).controller!.offset;
      final before = offset();
      expect(before, greaterThan(100));
      await t.tap(find.byKey(const ValueKey('library-select')));
      await t.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Delete selected');
      expect(t.widget<FilledButton>(button).onPressed, isNull);
      final bar = t.getRect(button);
      await t.drag(grid, const Offset(0, -220));
      await t.pumpAndSettle();
      expect(t.getRect(button), bar);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(offset(), closeTo(before, 1));
      expect(find.text('Library'), findsOneWidget);
      expect(button, findsNothing);
    },
  );
  testWidgets('desktop: preview source order, details, and reference handoff', (
    t,
  ) async {
    await mount(t, width: 1024);
    await t.tap(tile('b'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('1 / 2'), findsOneWidget);
    await t.tap(find.byTooltip('Next artwork'));
    await t.pump();
    expect(find.text('2 / 2'), findsOneWidget);
    await t.tap(find.text('Artwork details'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('North Press'), findsOneWidget);
    expect(find.text('12 × 6'), findsOneWidget);
    await t.tap(find.byType(CloseButton).last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byTooltip('Artwork actions'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Use as reference'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(used?['path'], 'images/a.png');
    expect(used?.containsKey('prompt'), false);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'deleting requires explicit confirmation and only removes selected rows',
    (t) async {
      await mount(t);
      await t.tap(find.byKey(const ValueKey('library-select')));
      await t.pump();
      await t.tap(tile('a'));
      await t.pump();
      expect(find.text('1 selected'), findsOneWidget);
      await t.tap(find.text('Delete selected'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Cancel'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(store.all('images'), hasLength(2));
      await t.tap(find.text('Delete selected'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Delete'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(store.get('images', 'a'), isNull);
      expect(store.get('images', 'b'), isNotNull);
      expect(t.takeException(), isNull);
    },
  );
}
