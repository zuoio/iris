import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/store.dart';

enum MaterialKind {
  person(['section', 'hairLength', 'hairStyle']),
  pose(['system', 'classification', 'view']),
  costume(['collection', 'classification', 'tag', 'view']);

  const MaterialKind(this.filters);
  final List<String> filters;
}

const galleryPageSize = 30;
const viewOrder = ['正面', '俯视', '仰视', '侧面', '斜侧', '背面'];
int viewRank(String view) {
  final rank = viewOrder.indexOf(view);
  return rank < 0 ? viewOrder.length : rank;
}

class GalleryItem {
  GalleryItem(this.data);
  final RecordMap data;
  late final kind = MaterialKind.values.byName(data['category']);
  String get id => data['id'];
  String get group => data['groupId'] ?? id;
  String get favoriteKey => '${kind.name}:$group';
  String get title => data['groupName'] ?? name;
  String get name => data['name'];
  String get description => data['description'];
  String get view => data['view'] ?? '';
  bool get depth => data['poseImage'] == 'depth';
  bool get local => data['source'] == 'local';
  // Match ai-pose's system/category rules, not free-form search keywords.
  bool get sensitive =>
      !local &&
      (data['sensitive'] == true ||
          data['敏感'] == true ||
          switch (kind) {
            MaterialKind.pose => values(
              'system',
            ).any(const {'全身单人・性感系', '双人缠绵'}.contains),
            MaterialKind.costume => values(
              'classification',
            ).any(const {'内衣・睡衣', '性感穿搭'}.contains),
            MaterialKind.person => false,
          });
  late final search =
      '$name $description ${data['searchText'] ?? ''} ${data['code'] ?? ''}'
          .toLowerCase();
  Iterable<String> values(String key) =>
      (data['facets']?[key] as List? ?? const []).cast<String>().where(
        (x) => x.isNotEmpty,
      );
  String get instruction {
    final fallback = description.isEmpty ? name : description;
    if (local) return fallback;
    return switch (kind) {
      MaterialKind.person =>
        (data['hairDescription'] as String? ?? '').isEmpty
            ? fallback
            : data['hairDescription'],
      MaterialKind.pose => depth ? '$name · 深度图' : name,
      MaterialKind.costume => '参考名称：$name',
    };
  }
}

typedef GalleryGroup = ({GalleryItem cover, List<GalleryItem> variants});

class GalleryCatalog {
  GalleryCatalog(Iterable<GalleryItem> items) {
    for (final item in items) {
      byId[item.id] = item;
      (groups[item.kind]![item.group] ??= []).add(item);
    }
    for (final group in groups[MaterialKind.pose]!.values) {
      group.sort((a, b) => viewRank(a.view).compareTo(viewRank(b.view)));
    }
  }
  final byId = <String, GalleryItem>{};
  final groups = {
    for (final kind in MaterialKind.values) kind: <String, List<GalleryItem>>{},
  };
  // Filter before resolving selections, facets, pages or preview variants.
  // Never mutate the source index: pending drafts still need their original IDs.
  late final sensitiveGroups = {
    for (final item in byId.values)
      if (item.sensitive) item.favoriteKey,
  };
  late final withoutSensitive = sensitiveGroups.isEmpty
      ? this
      : GalleryCatalog(
          byId.values.where(
            (item) => !sensitiveGroups.contains(item.favoriteKey),
          ),
        );

  static Future<GalleryCatalog> load() async {
    final bytes = await rootBundle.load('assets/gallery/catalog.bin');
    return compute(_decode, Uint8List.sublistView(bytes));
  }

  static GalleryCatalog _decode(Uint8List bytes) {
    final rows = jsonDecode(utf8.decode(gzip.decode(bytes))) as List;
    return GalleryCatalog(rows.cast<RecordMap>().map(GalleryItem.new));
  }

  List<String> options(MaterialKind kind, String key, bool depth) {
    final result = groups[kind]!.values
        .expand((g) => g)
        .where((v) => kind != MaterialKind.pose || v.depth == depth)
        .expand((v) => v.values(key))
        .toSet()
        .toList();
    if (key == 'view') {
      result.sort((a, b) => viewRank(a).compareTo(viewRank(b)));
    }
    return result;
  }

  List<GalleryGroup> browse(
    MaterialKind kind, {
    List<GalleryItem> uploads = const [],
    String query = '',
    Map<String, String> filters = const {},
    bool mine = false,
    bool depth = false,
  }) {
    final term = query.trim().toLowerCase();
    final facets = {if (kind == MaterialKind.pose) 'view': '正面', ...filters};
    final result = <GalleryGroup>[];
    for (final item in uploads) {
      if (item.kind == kind &&
          (mine ||
              filters.keys.every(
                (k) => kind == MaterialKind.pose && k == 'view',
              )) &&
          item.search.contains(term)) {
        result.add((cover: item, variants: [item]));
      }
    }
    if (!mine) {
      for (final variants in groups[kind]!.values) {
        final cover = variants
            .where(
              (item) =>
                  (kind != MaterialKind.pose || item.depth == depth) &&
                  facets.entries.every(
                    (f) => item.values(f.key).contains(f.value),
                  ) &&
                  item.search.contains(term),
            )
            .firstOrNull;
        if (cover != null) result.add((cover: cover, variants: variants));
      }
    }
    return result;
  }
}
