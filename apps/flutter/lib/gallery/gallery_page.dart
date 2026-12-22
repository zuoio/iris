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

part 'gallery_controls.dart';
part 'gallery_pager.dart';
part 'material_preview.dart';
part 'material_editor.dart';

String _kindName(BuildContext context, MaterialKind kind) => switch (kind) {
  MaterialKind.person => tr(context, '人物', 'Person'),
  MaterialKind.pose => tr(context, '姿势', 'Pose'),
  MaterialKind.costume => tr(context, '服饰', 'Outfit'),
};

class GalleryPage extends StatefulWidget {
  const GalleryPage({
    super.key,
    required this.studio,
    required this.onStudio,
    this.showSensitive = false,
  });
  final bool showSensitive;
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
  final favorites = <String>{};
  Set<String> hiddenGroups = const {};
  bool favoritesOnly = false;
  final filters = <String, String>{};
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
      await repo.saved;
      if (!mounted) return;
      favorites.addAll(repo.favorites);
      selected.addAll(repo.selection(null));
      final full = await repo.catalog();
      final index = widget.showSensitive ? full : full.withoutSensitive;
      await repo.saved;
      if (mounted) {
        setState(() {
          catalog = index;
          if (!widget.showSensitive) {
            hiddenGroups = full.sensitiveGroups;
            favorites.removeAll(hiddenGroups);
          }
          selected.addAll(repo.selection(index));
          if (filters.isEmpty &&
              search.text.isEmpty &&
              !favoritesOnly &&
              !mine) {
            restoreView();
          }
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
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> persist(Future<void> operation) async {
    try {
      await operation;
    } catch (_) {
      if (!mounted) return;
      await repo.saved;
      if (!mounted) return;
      setState(() {
        favorites
          ..clear()
          ..addAll(repo.favorites)
          ..removeAll(hiddenGroups);
        selected
          ..clear()
          ..addAll(repo.selection(catalog));
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              '未能保存图库偏好，请检查可用空间后重试。',
              'Could not save gallery preferences. Check free space and try again.',
            ),
          ),
        ),
      );
    }
  }

  void toggleFavorite(GalleryItem item) {
    final key = item.favoriteKey;
    setState(() {
      if (!favorites.remove(key)) favorites.add(key);
    });
    persist(repo.favorite(item, favorites.contains(key)));
  }

  void toggle(GalleryItem item) {
    setState(() {
      if (selected[item.kind]?.id == item.id) {
        selected.remove(item.kind);
      } else {
        selected[item.kind] = item;
      }
    });
    persist(repo.remember(item.kind, selected[item.kind]));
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
    if (favoritesOnly) {
      groups.removeWhere((g) => !favorites.contains(g.cover.favoriteKey));
    }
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
            SliverToBoxAdapter(child: controls()),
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
                      favoritesOnly &&
                              !favorites.any(
                                (key) => key.startsWith('${kind.name}:'),
                              )
                          ? t(
                              '还没有收藏，点图片右上角的爱心即可收藏。',
                              'Tap the heart on a material to save it here.',
                            )
                          : mine && search.text.isEmpty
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
                      mainAxisSpacing: 12,
                      mainAxisExtent: width * 1.28,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (ctx, i) => card(visible[i]),
                  );
                },
              ),
            ),
            if (pages > 1)
              SliverToBoxAdapter(
                child: _GalleryPager(
                  current: current + 1,
                  pages: pages,
                  onPage: (number) {
                    FocusScope.of(context).unfocus();
                    setState(() => page = number - 1);
                    scroll.jumpTo(0);
                  },
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
          ],
        ),
      ),
    );
  }

  Widget card(GalleryGroup group) {
    final item = group.cover;
    final favorite = favorites.contains(item.favoriteKey);
    final chosen = selected[kind]?.id == item.id;
    final theme = Theme.of(context), cs = theme.colorScheme;
    void preview() async {
      final result = await Navigator.push<_PreviewResult>(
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
      if (result == null || !mounted) return;
      switch (result.action) {
        case _PreviewAction.select:
          if (item.id != result.item.id) {
            depth = result.item.depth;
            if (result.item.view.isNotEmpty) filters['view'] = result.item.view;
            page = 0;
            if (scroll.hasClients) scroll.jumpTo(0);
          }
          toggle(result.item);
        case _PreviewAction.edit:
          await guard(() => editMaterial(result.item));
        case _PreviewAction.remove:
          await guard(() => deleteMaterial(result.item));
      }
    }

    return Card(
      key: ValueKey(item.id),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: true,
            label: t('预览 ${item.name}', 'Preview ${item.name}'),
            child: InkWell(
              onTap: busy ? null : preview,
              child: _thumbnail(context, repo, item),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton(
              tooltip: favorite
                  ? t('取消收藏', 'Remove from favorites')
                  : t('收藏', 'Add to favorites'),
              onPressed: busy ? null : () => toggleFavorite(item),
              isSelected: favorite,
              style: IconButton.styleFrom(
                backgroundColor: cs.surfaceContainer.withValues(alpha: .95),
                foregroundColor: favorite ? cs.tertiary : cs.onSurface,
                minimumSize: const Size.square(32),
                padding: const EdgeInsets.all(6),
              ),
              icon: Icon(
                favorite ? Icons.favorite : Icons.favorite_border,
                size: 19,
              ),
            ),
          ),
          Positioned(
            left: 8,
            bottom: 2,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: chosen ? cs.primary : cs.surfaceContainer,
                foregroundColor: chosen ? cs.onPrimary : cs.onSurface,
                minimumSize: const Size(44, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: theme.textTheme.labelMedium,
              ),
              onPressed: busy ? null : () => toggle(item),
              icon: Icon(chosen ? Icons.check : Icons.add, size: 16),
              label: Text(chosen ? t('已选择', 'Selected') : t('选择素材', 'Select')),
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
                            tooltip: item.name,
                            labelPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 7,
                            ),
                            avatar: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: SizedBox.square(
                                dimension: 24,
                                child: _thumbnail(context, repo, item),
                              ),
                            ),
                            label: Text(
                              [
                                _kindName(context, k),
                                if (item.view.isNotEmpty) item.view,
                                if (item.depth) t('深度', 'Depth'),
                              ].join(' · '),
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
