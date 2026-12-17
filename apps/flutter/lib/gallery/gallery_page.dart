import 'dart:io';
import 'dart:math' as math;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/lang.dart';
import '../core/store.dart';
import '../library/library.dart';
import '../studio/controller.dart';
import 'catalog.dart';
import 'creative.dart';
import 'repository.dart';

part 'material_preview.dart';
part 'material_editor.dart';

String _kindName(BuildContext context, MaterialKind kind) => switch (kind) {
  MaterialKind.person => tr(context, '人物', 'Person'),
  MaterialKind.pose => tr(context, '姿势', 'Pose'),
  MaterialKind.costume => tr(context, '服饰', 'Outfit'),
};

class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key, required this.studio, required this.onStudio});
  final StudioController studio;
  final VoidCallback onStudio;
  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  GalleryRepository get repo => widget.studio.gallery;
  final search = TextEditingController();
  final scroll = ScrollController();
  MaterialKind kind = MaterialKind.person;
  final selected = <MaterialKind, GalleryItem>{};
  final filters = <String, String>{};
  final covers = <String, GalleryItem>{};
  GalleryCatalog? catalog;
  CreativeSettings? settings;
  CreativeEntry? style;
  bool mine = false, depth = false, busy = false, failed = false;
  int page = 0;
  String t(String zh, String en) => tr(context, zh, en);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final config = await CreativeSettings.load(repo.store);
      if (!mounted) return;
      settings = config;
      style = config.styles.where((s) => s.id == 'portrait-photo').firstOrNull;
      final index = await repo.catalog();
      if (mounted) {
        setState(() {
          catalog = index;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void filter(VoidCallback change) {
    setState(() {
      change();
      page = 0;
      covers.clear();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void toggle(GalleryItem item) {
    setState(() {
      if (selected[item.kind]?.id == item.id) {
        selected.remove(item.kind);
      } else {
        selected[item.kind] = item;
      }
    });
  }

  Future<void> guard(Future<void> Function() operation) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await operation();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is MediaException
                  ? t(e.zh, e.en)
                  : t(
                      '操作失败，请检查图片权限和可用空间后重试。',
                      'Check photo permissions and free space, then try again.',
                    ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> next() async {
    final replace = widget.studio.hasNewDraft;
    if (replace &&
        !await _confirm(
          context,
          t('替换新创作草稿？', 'Replace new draft?'),
          t(
            '将替换新创作中已有的提示词和参考图，不会修改历史对话。',
            'The existing new draft’s prompt and images will be replaced. Conversations stay unchanged.',
          ),
          t('替换', 'Replace'),
        )) {
      return;
    }
    if (!mounted) return;
    await widget.studio.startGallery(
      selected,
      settings!.current.text,
      style,
      replace: replace,
    );
    if (mounted) widget.onStudio();
  }

  @override
  Widget build(BuildContext context) {
    final groups = (catalog ?? GalleryCatalog([])).browse(
      kind,
      uploads: repo.uploads,
      query: search.text,
      filters: filters,
      mine: mine,
      depth: depth,
    );
    final pages = math.max(1, (groups.length / galleryPageSize).ceil());
    final current = math.min(page, pages - 1);
    final visible = groups
        .skip(current * galleryPageSize)
        .take(galleryPageSize)
        .toList();
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(key: ValueKey('back-to-studio')),
        title: Text(t('素材图库', 'Materials')),
        actions: [
          IconButton(
            tooltip: t('上传素材', 'Add material'),
            onPressed: busy ? null : () => guard(() => editMaterial()),
            icon: const Icon(Icons.add_photo_alternate_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : bottom(),
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          controller: scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: controls(groups.length)),
            if (catalog == null && !failed && !mine)
              const SliverToBoxAdapter(child: LinearProgressIndicator()),
            if (failed)
              SliverToBoxAdapter(
                child: ListTile(
                  title: Text(t('预置目录暂不可用', 'Catalog unavailable')),
                  trailing: TextButton(
                    onPressed: () {
                      setState(() => failed = false);
                      load();
                    },
                    child: Text(t('重试', 'Retry')),
                  ),
                ),
              ),
            if (visible.isEmpty && (mine || catalog != null))
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      mine && search.text.isEmpty
                          ? t(
                              '还没有素材，点右上角添加图片。',
                              'No materials yet. Add a photo at the top right.',
                            )
                          : t(
                              '没有匹配的素材，请调整筛选条件。',
                              'No matches. Try adjusting your filters.',
                            ),
                    ),
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverLayoutBuilder(
                builder: (ctx, size) {
                  final columns = (size.crossAxisExtent / 172).round().clamp(
                    2,
                    6,
                  );
                  final width =
                      (size.crossAxisExtent - 12 * (columns - 1)) / columns;
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 14,
                      mainAxisExtent: width * 1.18 + 76,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (ctx, i) => card(visible[i]),
                  );
                },
              ),
            ),
            if (pages > 1)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 16,
                    children: [
                      for (final delta in [-1, 1]) ...[
                        if (delta == 1) Text('${current + 1} / $pages'),
                        IconButton(
                          tooltip: delta < 0
                              ? t('上一页', 'Previous page')
                              : t('下一页', 'Next page'),
                          icon: Icon(
                            delta < 0
                                ? Icons.chevron_left
                                : Icons.chevron_right,
                          ),
                          onPressed:
                              current + delta < 0 || current + delta >= pages
                              ? null
                              : () {
                                  setState(() => page = current + delta);
                                  scroll.jumpTo(0);
                                },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
          ],
        ),
      ),
    );
  }

  Widget controls(int count) {
    final labels = {
      'section': t('人像分区', 'Section'),
      'hairLength': t('发长', 'Hair length'),
      'hairStyle': t('发型', 'Hairstyle'),
      'system': t('姿势体系', 'System'),
      'classification': t('分类', 'Category'),
      'view': t('视角', 'View'),
      'collection': t('服饰来源', 'Collection'),
      'tag': t('标签', 'Tag'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            spacing: 6,
            children: [
              for (final k in MaterialKind.values)
                Expanded(
                  child: ChoiceChip(
                    showCheckmark: false,
                    selected: k == kind,
                    label: Center(
                      child: Text(_kindName(context, k), maxLines: 1),
                    ),
                    avatar: selected.containsKey(k)
                        ? Icon(
                            Icons.check,
                            size: 16,
                            color: k == kind
                                ? Theme.of(context).colorScheme.surface
                                : Theme.of(context).colorScheme.tertiary,
                          )
                        : null,
                    onSelected: (_) => filter(() {
                      kind = k;
                      search.clear();
                      filters.clear();
                      mine = false;
                      final previous = selected[k];
                      depth = previous?.depth ?? false;
                      if (previous != null && previous.view.isNotEmpty) {
                        filters['view'] = previous.view;
                      }
                    }),
                  ),
                ),
            ],
          ),
          TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            onChanged: (_) => filter(() {}),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: t('搜索素材', 'Search materials'),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: t('清除搜索', 'Clear search'),
                      onPressed: () => filter(search.clear),
                      icon: const Icon(Icons.close, size: 18),
                    ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                FilterChip(
                  label: Text(t('我的素材', 'My materials')),
                  selected: mine,
                  onSelected: (v) => filter(() {
                    mine = v;
                    filters.clear();
                  }),
                ),
                if (kind == MaterialKind.pose)
                  for (final mode in [false, true])
                    ChoiceChip(
                      label: Text(mode ? t('深度', 'Depth') : t('白模', 'Model')),
                      selected: depth == mode && !mine,
                      onSelected: (_) => filter(() {
                        depth = mode;
                        mine = false;
                        filters.remove('view');
                      }),
                    ),
                for (final field in kind.filters)
                  if (catalog != null)
                    Builder(
                      builder: (ctx) {
                        final active =
                            filters[field] ??
                            (kind == MaterialKind.pose && field == 'view'
                                ? '正面'
                                : null);
                        return PopupMenuButton<String>(
                          tooltip: labels[field],
                          color: Theme.of(ctx).colorScheme.surfaceContainer,
                          initialValue: active,
                          onSelected: (v) => filter(() {
                            mine = false;
                            if (v.isEmpty) {
                              filters.remove(field);
                            } else {
                              filters[field] = v;
                            }
                          }),
                          itemBuilder: (_) => [
                            if (kind != MaterialKind.pose || field != 'view')
                              CheckedPopupMenuItem(
                                value: '',
                                checked: active == null,
                                child: Text(t('全部', 'All')),
                              ),
                            for (final v in catalog!.options(
                              kind,
                              field,
                              depth,
                            ))
                              CheckedPopupMenuItem(
                                value: v,
                                checked: v == active,
                                child: Text(v),
                              ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                Text(
                                  active ?? labels[field]!,
                                  style: Theme.of(ctx).textTheme.labelMedium,
                                ),
                                const Icon(Icons.expand_more, size: 16),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
              ],
            ),
          ),
          Text(
            t('$count 组素材 · 每类可选一张', '$count groups · One per category'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget card(GalleryGroup group) {
    final item = group.cover.local
        ? group.cover
        : covers[group.cover.group] ?? group.cover;
    final chosen = selected[kind]?.id == item.id;
    final views = group.variants.where((v) => v.depth == item.depth).toList();
    final theme = Theme.of(context), cs = theme.colorScheme;
    void preview() async {
      final result = await Navigator.push<GalleryItem>(
        context,
        MaterialPageRoute(
          builder: (_) => _Preview(
            repo: repo,
            variants: group.variants,
            initial: item,
            selected: selected[kind],
          ),
        ),
      );
      if (result != null && mounted) {
        covers[item.group] = result;
        toggle(result);
      }
    }

    return Card(
      key: ValueKey(item.id),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Semantics(
                  button: true,
                  label: t('预览 ${item.name}', 'Preview ${item.name}'),
                  child: InkWell(
                    onTap: preview,
                    child: _thumbnail(context, repo, item),
                  ),
                ),
                Positioned(
                  left: 6,
                  bottom: 2,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: chosen
                          ? cs.tertiary
                          : cs.surfaceContainer,
                      foregroundColor: chosen ? cs.onTertiary : cs.onSurface,
                      minimumSize: const Size(44, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      textStyle: theme.textTheme.labelSmall,
                    ),
                    onPressed: busy ? null : () => toggle(item),
                    icon: Icon(chosen ? Icons.check : Icons.add, size: 15),
                    label: Text(
                      chosen ? t('已选择', 'Selected') : t('选择素材', 'Select'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 76,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: preview,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: theme.textTheme.labelLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (item.description.isNotEmpty)
                            Text(
                              item.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (views.length > 1)
                  PopupMenuButton<GalleryItem>(
                    tooltip: t('切换视角', 'Change view'),
                    icon: const Icon(Icons.view_carousel_outlined, size: 19),
                    initialValue: item,
                    color: cs.surfaceContainer,
                    onSelected: (next) => setState(() {
                      covers[item.group] = next;
                      if (chosen) selected[kind] = next;
                    }),
                    itemBuilder: (_) => [
                      for (final view in views)
                        PopupMenuItem(
                          value: view,
                          child: Row(
                            spacing: 10,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: SizedBox.square(
                                  dimension: 36,
                                  child: _thumbnail(context, repo, view),
                                ),
                              ),
                              Flexible(child: Text(view.view)),
                              if (view.id == item.id)
                                Icon(Icons.check, size: 18, color: cs.tertiary),
                            ],
                          ),
                        ),
                    ],
                  ),
                if (item.local)
                  PopupMenuButton<String>(
                    tooltip: t('管理素材', 'Manage material'),
                    onSelected: (v) => guard(
                      () => v == 'edit'
                          ? editMaterial(item)
                          : deleteMaterial(item),
                    ),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(t('编辑', 'Edit')),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(t('删除', 'Delete')),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget bottom() {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 6,
                    children: [
                      for (final k in MaterialKind.values)
                        if (selected[k] case final item?)
                          InputChip(
                            label: Text(
                              '${_kindName(context, k)} · ${item.name}${item.depth ? t(' · 深度', ' · Depth') : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onDeleted: busy ? null : () => toggle(item),
                          ),
                    ],
                  ),
                ),
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: PopupMenuButton<String>(
                      tooltip: t('画风预设', 'Style presets'),
                      initialValue: style?.id ?? '',
                      color: cs.surfaceContainer,
                      onSelected: (id) => setState(
                        () => style = settings?.styles
                            .where((s) => s.id == id)
                            .firstOrNull,
                      ),
                      itemBuilder: (_) => [
                        CheckedPopupMenuItem(
                          value: '',
                          checked: style == null,
                          child: Text(t('无预设', 'No preset')),
                        ),
                        for (final s in settings?.styles ?? <CreativeEntry>[])
                          CheckedPopupMenuItem(
                            value: s.id,
                            checked: style?.id == s.id,
                            child: Text(s.name),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          spacing: 6,
                          children: [
                            Icon(
                              Icons.palette_outlined,
                              size: 19,
                              color: cs.tertiary,
                            ),
                            Flexible(
                              child: Text(
                                style?.name ?? t('无预设', 'No preset'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.expand_more, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: busy || selected.isEmpty || settings == null
                        ? null
                        : () => guard(next),
                    child: Text(t('下一步', 'Next')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
