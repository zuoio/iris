part of 'library.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.library,
    required this.onUseReference,
    this.onCreate,
    this.leading,
  });
  final Widget? leading;
  final MediaLibrary library;
  final UseReference onUseReference;
  final VoidCallback? onCreate;
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _search = TextEditingController();
  bool _favorites = false, _oldest = false, _selecting = false;
  final _selected = <String>{};
  int _limit = 36;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter(VoidCallback change) => setState(() {
    change();
    _limit = 36;
    _selected.clear();
    _selecting = false;
  });
  void _toggle(String id) {
    if (!_selected.contains(id) && _selected.length >= 100) {
      _notice(
        context,
        tr(context, '最多选择 100 张作品。', 'Select up to 100 artworks.'),
      );
      return;
    }
    setState(() {
      _selecting = true;
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library.store,
    builder: (context, _) {
      final library = widget.library;
      final all = library.store.all('images');
      final query = _search.text.trim().toLowerCase();
      final rows =
          all
              .where(
                (row) =>
                    (!_favorites || row['favorite'] == true) &&
                    ['prompt', 'model', 'providerName', 'ratio'].any(
                      (k) => '${row[k] ?? ''}'.toLowerCase().contains(query),
                    ),
              )
              .toList()
            ..sort((a, b) {
              final t = (a['createdAt'] as int? ?? 0).compareTo(
                b['createdAt'] as int? ?? 0,
              );
              final order = t != 0 ? t : '${a['id']}'.compareTo('${b['id']}');
              return _oldest ? order : -order;
            });
      final selected = _selected.intersection(
        rows.map((r) => r['id'] as String).toSet(),
      );
      final visible = rows.take(_limit).toList();
      final theme = Theme.of(context);
      return Scaffold(
        appBar: AppBar(
          leading: widget.leading,
          title: Text(tr(context, '作品库', 'Library')),
          actions: [
            IconButton(
              tooltip: _selecting
                  ? tr(context, '退出选择', 'Exit selection')
                  : tr(context, '选择作品', 'Select artworks'),
              icon: Icon(_selecting ? Icons.close : Icons.checklist, size: 20),
              onPressed: all.isEmpty
                  ? null
                  : () => setState(() {
                      _selecting = !_selecting;
                      _selected.clear();
                    }),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: CustomScrollView(
            key: const PageStorageKey('library.scroll'),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          context,
                          '${all.length} 张作品 · 保存在本机',
                          '${all.length} artworks · On this device',
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      PaperPanel(
                        padding: const EdgeInsets.all(3),
                        child: Row(
                          children: [
                            for (final mode in [false, true])
                              Expanded(
                                child: Material(
                                  color: _favorites == mode
                                      ? theme.colorScheme.onSurface
                                      : Colors.transparent,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Semantics(
                                    selected: _favorites == mode,
                                    button: true,
                                    child: InkWell(
                                      onTap: () =>
                                          _filter(() => _favorites = mode),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                          horizontal: 4,
                                        ),
                                        child: Text(
                                          mode
                                              ? tr(
                                                  context,
                                                  '收藏',
                                                  'Favorites only',
                                                )
                                              : tr(
                                                  context,
                                                  '全部作品',
                                                  'All artworks',
                                                ),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: _favorites == mode
                                                ? theme.colorScheme.surface
                                                : theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _search,
                              onChanged: (_) => _filter(() {}),
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 12,
                                ),
                                prefixIcon: const Icon(Icons.search, size: 19),
                                hintText: tr(
                                  context,
                                  '搜索作品',
                                  'Search artworks',
                                ),
                                suffixIcon: _search.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: tr(
                                          context,
                                          '清除搜索',
                                          'Clear search',
                                        ),
                                        onPressed: () => _filter(_search.clear),
                                        icon: const Icon(Icons.close, size: 18),
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.outlined(
                            tooltip: _oldest
                                ? tr(context, '最早优先', 'Oldest first')
                                : tr(context, '最新优先', 'Newest first'),
                            onPressed: () => _filter(() => _oldest = !_oldest),
                            icon: Icon(
                              _oldest ? Icons.arrow_upward : Icons.swap_vert,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 13),
                      const Divider(),
                      const SizedBox(height: 10),
                      if (_selecting)
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          children: [
                            Text(
                              tr(
                                context,
                                '已选 ${selected.length} 张',
                                '${selected.length} selected',
                              ),
                            ),
                            TextButton.icon(
                              icon: const Icon(Icons.delete_outline),
                              label: Text(
                                tr(context, '删除所选', 'Delete selected'),
                              ),
                              onPressed: selected.isEmpty
                                  ? null
                                  : () async {
                                      if (await _confirmDelete(
                                            context,
                                            library,
                                            selected,
                                          ) &&
                                          mounted) {
                                        setState(() {
                                          _selected.clear();
                                          _selecting = false;
                                        });
                                      }
                                    },
                            ),
                          ],
                        ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PaperPanel(
                            padding: const EdgeInsets.all(17),
                            child: Icon(
                              all.isEmpty
                                  ? Icons.photo_library_outlined
                                  : Icons.search_off,
                              size: 29,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            all.isEmpty
                                ? tr(context, '还没有作品', 'No artworks yet')
                                : tr(
                                    context,
                                    '未找到匹配的作品',
                                    'No matching artworks',
                                  ),
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (all.isEmpty)
                            Text(
                              tr(
                                context,
                                '生成成功的图片会保存在这里。',
                                'Your generated images will appear here.',
                              ),
                              textAlign: TextAlign.center,
                            ),
                          if (all.isEmpty && widget.onCreate != null) ...[
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: widget.onCreate,
                              child: Text(
                                tr(
                                  context,
                                  '开始第一张创作',
                                  'Create your first image',
                                ),
                              ),
                            ),
                          ] else if (all.isNotEmpty)
                            TextButton(
                              onPressed: () => _filter(() {
                                _search.clear();
                                _favorites = false;
                              }),
                              child: Text(tr(context, '清除筛选', 'Clear filters')),
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate: _ArchiveGrid([
                      for (final row in visible)
                        ((row['height'] as num?) ?? 1) /
                            ((row['width'] as num?) ?? 1),
                    ]),
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final row = visible[i],
                          id = row['id'] as String,
                          chosen = selected.contains(id);
                      final label = (row['prompt'] as String? ?? '').trim();
                      return Material(
                        key: ValueKey(id),
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _Thumbnail(
                              library: library,
                              path: row['path'] as String,
                            ),
                            Material(
                              color: Colors.transparent,
                              child: Semantics(
                                button: true,
                                selected: _selecting ? chosen : null,
                                label: label.isEmpty
                                    ? tr(context, '查看作品', 'View artwork')
                                    : label,
                                child: InkWell(
                                  onTap: () => _selecting
                                      ? _toggle(id)
                                      : showArtwork(
                                          context,
                                          library,
                                          [
                                            for (final r in rows)
                                              r['id'] as String,
                                          ],
                                          i,
                                          onUseReference: widget.onUseReference,
                                        ),
                                  onLongPress: () => _toggle(id),
                                ),
                              ),
                            ),
                            if (_selecting)
                              IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: chosen
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.outlineVariant,
                                      width: chosen ? 3 : 1,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Align(
                                    alignment: Alignment.topRight,
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Icon(
                                        chosen
                                            ? Icons.check_circle
                                            : Icons.circle_outlined,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              Positioned(
                                top: 2,
                                right: 2,
                                child: IconButton.filledTonal(
                                  tooltip: row['favorite'] == true
                                      ? tr(context, '取消收藏', 'Remove favorite')
                                      : tr(context, '收藏作品', 'Favorite artwork'),
                                  icon: Icon(
                                    row['favorite'] == true
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    size: 18,
                                  ),
                                  onPressed: () => _guard(
                                    context,
                                    () => library.favorite(
                                      id,
                                      row['favorite'] != true,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: visible.length < rows.length
                      ? OutlinedButton(
                          onPressed: () => setState(() => _limit += 36),
                          child: Text(tr(context, '继续加载', 'Load more')),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail({required this.library, required this.path});
  final MediaLibrary library;
  final String path;
  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  late Future<File> _file;
  @override
  void initState() {
    super.initState();
    _file = widget.library.thumbnail(widget.path);
  }

  @override
  void didUpdateWidget(covariant _Thumbnail old) {
    super.didUpdateWidget(old);
    if (old.library != widget.library || old.path != widget.path) {
      _file = widget.library.thumbnail(widget.path);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<File>(
    future: _file,
    builder: (context, s) {
      if (s.hasError) return _missing(context);
      if (!s.hasData) {
        return const Center(
          child: SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      return Image.file(
        s.data!,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (context, _, _) => _missing(context),
      );
    },
  );
}

Widget _missing(BuildContext context) => Center(
  child: Icon(
    Icons.broken_image_outlined,
    semanticLabel: tr(context, '图片不可用', 'Image unavailable'),
  ),
);
void _notice(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
Future<bool> _guard(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } catch (e) {
    if (context.mounted) {
      _notice(
        context,
        e is MediaException
            ? tr(context, e.zh, e.en)
            : tr(
                context,
                '操作未完成，请检查文件、权限和可用空间后重试。',
                'Action not completed. Check the file, permissions and free space, then try again.',
              ),
      );
    }
    return false;
  }
}

Future<bool> _confirmDelete(
  BuildContext context,
  MediaLibrary library,
  Set<String> ids,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(
        tr(ctx, '删除 ${ids.length} 张作品？', 'Delete ${ids.length} artwork(s)?'),
      ),
      content: Text(
        tr(
          ctx,
          '作品会从作品库和会话的结果中移除。已使用的参考图和已导出的副本会保留。',
          'These results will be removed from the library and conversations. References in use and exported copies will remain.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr(ctx, '取消', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr(ctx, '删除', 'Delete')),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  return _guard(context, () => library.deleteArtworks(ids));
}

// Place each image in the shortest column using its stored dimensions. The
// sliver still builds only visible children; assets are never cropped square.
class _ArchiveGrid extends SliverGridDelegate {
  const _ArchiveGrid(this.ratios);
  final List<double> ratios;
  @override
  SliverGridLayout getLayout(SliverConstraints c) {
    final columns = (c.crossAxisExtent / 180).round().clamp(2, 6);
    const gap = 9.0;
    final w = (c.crossAxisExtent - (columns - 1) * gap) / columns;
    final ends = List<double>.filled(columns, 0);
    final tiles = <SliverGridGeometry>[];
    for (final ratio in ratios) {
      final j = ends.indexOf(ends.reduce(math.min));
      final h = math.max(50.0, w * ratio.clamp(.1, 8));
      tiles.add(
        SliverGridGeometry(
          scrollOffset: ends[j],
          crossAxisOffset: j * (w + gap),
          mainAxisExtent: h,
          crossAxisExtent: w,
        ),
      );
      ends[j] += h + gap;
    }
    return _ArchiveLayout(tiles, math.max(0, ends.reduce(math.max) - gap));
  }

  @override
  bool shouldRelayout(_ArchiveGrid old) => true;
}

class _ArchiveLayout extends SliverGridLayout {
  const _ArchiveLayout(this.tiles, this.height);
  final List<SliverGridGeometry> tiles;
  final double height;
  @override
  SliverGridGeometry getGeometryForChildIndex(int index) => tiles[index];
  @override
  int getMinChildIndexForScrollOffset(double offset) {
    final i = tiles.indexWhere((v) => v.trailingScrollOffset >= offset);
    return i < 0 ? math.max(0, tiles.length - 1) : i;
  }

  @override
  int getMaxChildIndexForScrollOffset(double offset) {
    final i = tiles.lastIndexWhere((v) => v.scrollOffset <= offset);
    return math.max(0, i);
  }

  @override
  double computeMaxScrollOffset(int count) => height;
}
