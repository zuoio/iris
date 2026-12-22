import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/gallery/catalog.dart';
import 'package:iris_mobile/gallery/creative.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GalleryCatalog catalog;
  setUpAll(() async {
    catalog = await GalleryCatalog.load();
  });
  test('offline catalog groups views, filters and preserves depth', () {
    expect(catalog.byId.length, 6011);
    expect(
      catalog.byId.values.every(
        (e) => Uri.parse(e.data['originalUrl']).scheme == 'https',
      ),
      isTrue,
    );
    for (final kind in MaterialKind.values) {
      expect(catalog.browse(kind).length, greaterThan(galleryPageSize));
      for (final field in kind.filters) {
        final options = catalog.options(kind, field, false);
        expect(options, isNotEmpty);
        expect(
          catalog
              .browse(kind, filters: {field: options.first})
              .every((g) => g.cover.values(field).contains(options.first)),
          isTrue,
        );
      }
    }
    final poses = catalog.browse(MaterialKind.pose, depth: true);
    expect(poses, isNotEmpty);
    expect(poses.every((g) => g.cover.depth && g.cover.view == '正面'), isTrue);
    expect(poses.first.variants.any((v) => !v.depth), isTrue);
    expect(catalog.browse(MaterialKind.pose, mine: true), isEmpty);
  });
  test(
    'bundled ai-pose flags exclude entire groups from every browsing path',
    () {
      final safe = catalog.withoutSensitive;
      expect(catalog.sensitiveGroups, hasLength(474));
      expect(safe.byId, hasLength(4324));
      expect(safe.byId.values.any((v) => v.sensitive), isFalse);
      expect(
        safe.groups[MaterialKind.person]!.length,
        catalog.groups[MaterialKind.person]!.length,
      );
      for (final depth in [false, true]) {
        final systems = safe.options(MaterialKind.pose, 'system', depth);
        expect(systems, unorderedEquals(['全身单人・标准系', '上半身单人']));
        expect(
          safe.browse(MaterialKind.pose, query: '双人缠绵', depth: depth),
          isEmpty,
        );
      }
      final categories = safe.options(
        MaterialKind.costume,
        'classification',
        false,
      );
      expect(categories, isNot(contains('内衣・睡衣')));
      expect(categories, isNot(contains('性感穿搭')));
      expect(
        safe.browse(MaterialKind.costume, filters: {'classification': '性感穿搭'}),
        isEmpty,
      );
      expect(catalog.byId, hasLength(6011));
      expect(
        catalog.browse(MaterialKind.pose, filters: {'system': '双人缠绵'}),
        isNotEmpty,
      );
    },
  );
  test('a flagged alternate view cannot surface through a different cover', () {
    final index = GalleryCatalog([
      GalleryItem({'id': 'regular', 'groupId': 'pair', 'category': 'costume'}),
      GalleryItem({
        'id': 'flag',
        'groupId': 'pair',
        'category': 'costume',
        '敏感': true,
      }),
      GalleryItem({
        'id': 'local',
        'category': 'costume',
        'source': 'local',
        'name': '内衣・睡衣',
      }),
    ]);
    expect(index.withoutSensitive.byId.keys, ['local']);
  });
  test('number selected categories only, preserve literal text and append style once', () {
    final pose = catalog.browse(MaterialKind.pose, depth: true).first.cover;
    final items = {
      MaterialKind.costume: catalog.browse(MaterialKind.costume).first.cover,
      MaterialKind.pose: pose,
    };
    const style = CreativeEntry('film', '胶片', '暖色。');
    expect(
      galleryPrompt(
        r'人物${person.image} $pose.image ${pose.instruction} $costume.image $style.instruction',
        items,
        style,
      ),
      '人物 图1 ${pose.name} · 深度图 图2 暖色',
    );
    expect(
      galleryPrompt(r'${recipe.faceless}', items, style),
      contains('风格：暖色。'),
    );
    expect(galleryPrompt(r'${recipe.faceless}', items, null), contains('无脸展示'));
    for (final invalid in [
      r'${pose.image',
      r'$style.image',
      r'${missing}',
      r'$pose.image.x',
    ]) {
      expect(validTemplate(invalid), isFalse);
    }
  });
  test('editable defaults and active template persist independently', () async {
    final store = await IrisStore.memory();
    addTearDown(store.close);
    final settings = await CreativeSettings.load(store);
    expect(settings.styles.length, 11);
    expect(settings.current.text, startsWith('请根据提供的 3 张参考图'));
    settings.templates.add(const CreativeEntry('new', '自定义', r'$person.name'));
    settings.active = 'new';
    settings.styles.clear();
    await settings.save(store);
    final saved = await CreativeSettings.load(store);
    expect(saved.current.text, r'$person.name');
    expect(saved.styles, isEmpty);
  });
}
