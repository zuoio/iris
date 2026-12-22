// Recipe and preset text adapted from Anhao. See assets/gallery/notices.txt.
import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/store.dart';
import 'catalog.dart';

class CreativeEntry {
  const CreativeEntry(this.id, this.name, this.text);
  final String id, name, text;
  factory CreativeEntry.read(RecordMap row) =>
      CreativeEntry(row['id'], row['name'], row['body'] ?? row['description']);
  RecordMap encode(String key) => {
    'id': id,
    'name': name.trim(),
    key: text.trim(),
  };
}

class CreativeSettings {
  CreativeSettings(this.templates, this.styles, this.active, this.defaultBody);
  final List<CreativeEntry> templates, styles;
  String active;
  final String defaultBody;
  CreativeEntry get current => templates.firstWhere((e) => e.id == active);
  static Future<CreativeSettings> load(IrisStore store) async {
    final defaults = jsonDecode(
      await rootBundle.loadString('assets/gallery/defaults.json'),
    ) as RecordMap;
    final row = store.get('gallery', 'creative') ?? defaults;
    List<CreativeEntry> entries(String key) =>
        (row[key] as List).cast<RecordMap>().map(CreativeEntry.read).toList();
    return CreativeSettings(
      entries('templates'),
      entries('styles'),
      row['activeTemplateId'],
      defaults['templates'][0]['body'],
    );
  }

  Future<void> save(IrisStore store) {
    bool valid(List<CreativeEntry> entries, int limit) =>
        entries.length <= 24 &&
        entries.map((e) => e.id).toSet().length == entries.length &&
        entries.every(
          (e) =>
              e.name.trim().isNotEmpty &&
              e.name.length <= 60 &&
              e.text.trim().isNotEmpty &&
              e.text.length <= limit,
        );
    if (!valid(templates, 6000) ||
        !valid(styles, 1200) ||
        !templates.any((e) => e.id == active) ||
        templates.any((e) => !validTemplate(e.text))) {
      throw const FormatException();
    }
    return store.put('gallery', 'creative', {
      'activeTemplateId': active,
      'templates': [for (final e in templates) e.encode('body')],
      'styles': [for (final e in styles) e.encode('description')],
    });
  }
}

const templateFields = {
  'person': ['image', 'name', 'description', 'instruction'],
  'pose': ['image', 'name', 'description', 'instruction'],
  'costume': ['image', 'name', 'description', 'instruction'],
  'style': ['name', 'description', 'instruction'],
  'recipe': ['faceless'],
};
final _token = RegExp(
  r'\$\{([^{}]*)\}|\$((?:person|pose|costume|style|recipe)(?:\.[A-Za-z_][A-Za-z_0-9]*)+)',
);
Iterable<RegExpMatch> templateTokens(String body) => _token.allMatches(body);
String _key(Match m) => (m[1] ?? m[2]!).trim();
bool validTemplate(String body) =>
    !body.replaceAll(_token, '').contains(r'${') &&
    templateTokens(body).every((m) {
      final path = _key(m).split('.');
      return path.length == 2 &&
          (templateFields[path.first]?.contains(path.last) ?? false);
    });

String galleryPrompt(
  String body,
  Map<MaterialKind, GalleryItem> selected,
  CreativeEntry? style,
) {
  final fields = <String, String>{};
  var i = 0;
  for (final kind in MaterialKind.values) {
    final item = selected[kind];
    if (item == null) continue;
    fields.addAll({
      '${kind.name}.image': '图${++i}',
      '${kind.name}.name': item.name,
      '${kind.name}.description': item.description,
      '${kind.name}.instruction': item.instruction,
    });
  }
  final faceless =
      !selected.containsKey(MaterialKind.person) && selected.length == 2;
  if (faceless) fields['recipe.faceless'] = '• 无脸展示：生成一位穿着参考服装的成年展示人物，脸部保持无五官的自然肤色表面，不添加眼睛、鼻子、嘴巴或具体人物身份；全身裸露皮肤的颜色统一，不照搬服装图或姿势图的灰白人台材质。';
  if (style != null) {
    fields.addAll({
      'style.name': style.name,
      'style.description': style.text,
      'style.instruction': style.text
          .trim()
          .replaceFirst(RegExp(r'[。！!？?；;.]+$'), '')
          .trimRight(),
    });
  }
  var result = body.replaceAllMapped(_token, (m) => fields[_key(m)] ?? '');
  if (style != null &&
      !templateTokens(body).any((m) => _key(m).startsWith('style.'))) {
    final text = style.text.trim();
    final sentence = RegExp(r'[。！？.!?]$').hasMatch(text)
        ? text
        : '${text.replaceFirst(RegExp(r'[；;]$'), '')}。';
    result +=
        '\n• 风格：$sentence ${faceless ? '人物比例协调，手部自然，脸部无五官，光影统一。' : '人物比例协调，手部与五官自然，光影统一。'}';
  }
  return result
      .split('\n')
      .map((s) => s.trimRight())
      .where((s) => s.isNotEmpty)
      .join('\n')
      .trim();
}
