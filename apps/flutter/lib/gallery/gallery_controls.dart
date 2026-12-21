part of 'gallery_page.dart';

extension _BrowseMaterials on _GalleryPageState {
  void switchKind(MaterialKind next) {
    if (next == kind) return;
    filter(() {
      kind = next;
      search.clear();
      filters.clear();
      favoritesOnly = false;
      restoreView();
    });
  }

  void restoreView() {
    final previous = selected[kind];
    mine = previous?.local ?? false;
    depth = previous?.depth ?? false;
    if (previous != null && previous.view.isNotEmpty) {
      filters['view'] = previous.view;
    }
  }

  // Only replace a chosen variant if this group actually has the requested view.
  void changeView(String? view, bool useDepth) {
    filter(() {
      depth = useDepth;
      mine = false;
      if (view == null || view.isEmpty) {
        filters.remove('view');
      } else {
        filters['view'] = view;
      }
      final current = selected[kind];
      if (current == null || current.local) return;
      final variants = catalog?.groups[kind]?[current.group];
      final next = variants
          ?.where(
            (v) =>
                v.depth == depth &&
                (view == null || view.isEmpty || v.view == view),
          )
          .firstOrNull;
      if (next != null && next.id != current.id) {
        selected[kind] = next;
        persist(repo.remember(kind, next));
      }
    });
  }

  Widget controls() {
    final cs = Theme.of(context).colorScheme;
    final quick = switch (kind) {
      MaterialKind.person => 'section',
      MaterialKind.pose => 'system',
      MaterialKind.costume => 'collection',
    };
    final choices = catalog?.options(kind, quick, depth) ?? const <String>[];
    Widget inset(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: child,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        spacing: 6,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          inset(
            Row(
              spacing: 6,
              children: [
                for (final k in MaterialKind.values)
                  Expanded(
                    child: Semantics(
                      selected: k == kind,
                      child: TextButton(
                        key: ValueKey('gallery-${k.name}'),
                        style: TextButton.styleFrom(
                          backgroundColor: k == kind
                              ? cs.primary
                              : cs.surfaceContainerHigh,
                          foregroundColor: k == kind
                              ? cs.onPrimary
                              : cs.onSurfaceVariant,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => switchKind(k),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 4,
                          children: [
                            if (selected.containsKey(k))
                              const Icon(Icons.check, size: 16),
                            Flexible(
                              child: Text(
                                _kindName(context, k),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          inset(
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: TextField(
                    controller: search,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => filter(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      hintText: t('搜索素材', 'Search materials'),
                      hintMaxLines: 1,
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: t('清除搜索', 'Clear search'),
                              onPressed: () => filter(search.clear),
                              icon: const Icon(Icons.close, size: 18),
                            ),
                    ),
                  ),
                ),
                if (kind == MaterialKind.pose)
                  _PoseMode(
                    value: depth,
                    onChanged: (v) => changeView(filters['view'] ?? '正面', v),
                  ),
              ],
            ),
          ),
          inset(
            Row(
              spacing: 8,
              children: [
                for (final field in kind.filters.where(
                  (field) => field != quick,
                ))
                  Expanded(child: dropdown(field)),
              ],
            ),
          ),
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) {
              final edge = 16 / bounds.width;
              return LinearGradient(
                colors: const [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
                stops: [0, edge, 1 - edge, 1],
              ).createShader(bounds);
            },
            child: SingleChildScrollView(
              key: ValueKey(kind),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(t('我的素材', 'My materials')),
                    selected: mine,
                    onSelected: (v) => filter(() {
                      favoritesOnly = false;
                      mine = v;
                      filters.clear();
                    }),
                  ),
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(t('我的收藏', 'Favorites')),
                    selected: favoritesOnly,
                    onSelected: (v) => filter(() {
                      mine = false;
                      favoritesOnly = v;
                      filters.remove(quick);
                    }),
                  ),
                  for (final option in choices)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(switch (option) {
                        '造型氛围' => t('氛围素材', 'Mood'),
                        '正脸参考' => t('正脸参考', 'Front view'),
                        _ => option,
                      }),
                      selected: filters[quick] == option,
                      onSelected: (v) => filter(() {
                        mine = false;
                        favoritesOnly = false;
                        if (v) {
                          filters[quick] = option;
                        } else {
                          filters.remove(quick);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget dropdown(String field) {
    final theme = Theme.of(context), cs = theme.colorScheme;
    final title = switch (field) {
      'hairLength' => t('发长', 'Hair length'),
      'hairStyle' => t('发型', 'Hairstyle'),
      'classification' => t('分类', 'Category'),
      'tag' => t('标签', 'Tag'),
      _ => t('视角', 'View'),
    };
    final poseView = field == 'view' && kind == MaterialKind.pose;
    final active = filters[field] ?? (poseView ? '正面' : null);
    final options = catalog?.options(kind, field, depth) ?? const <String>[];
    return PopupMenuButton<String>(
      key: ValueKey('gallery-filter-$field'),
      tooltip: title,
      enabled: options.isNotEmpty,
      color: cs.surfaceContainer,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outlineVariant),
      ),
      constraints: const BoxConstraints(minWidth: 156, maxWidth: 300),
      onSelected: (v) {
        if (field == 'view') {
          changeView(v, depth);
          return;
        }
        filter(() {
          mine = false;
          if (v.isEmpty) {
            filters.remove(field);
          } else {
            filters[field] = v;
          }
        });
      },
      itemBuilder: (_) => [
        if (!poseView)
          CheckedPopupMenuItem(
            value: '',
            checked: active == null,
            child: Text(t('全部', 'All')),
          ),
        for (final v in options)
          CheckedPopupMenuItem(
            value: v,
            checked: v == active,
            child: Text(
              v,
              style: TextStyle(color: v == active ? cs.tertiary : cs.onSurface),
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 42),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                active ?? title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: active != null ? cs.onSurface : cs.onSurfaceVariant,
                ),
              ),
            ),
            Icon(Icons.expand_more, size: 18, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _PoseMode extends StatelessWidget {
  const _PoseMode({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    Widget segment(bool depth, String label) {
      final selected = depth == value;
      return Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          style: TextButton.styleFrom(
            backgroundColor: selected
                ? (dark ? cs.surfaceContainerHighest : cs.surfaceContainer)
                : Colors.transparent,
            foregroundColor: selected ? cs.tertiary : cs.onSurfaceVariant,
            shadowColor: cs.shadow.withValues(alpha: .22),
            elevation: selected ? 1 : 0,
            minimumSize: const Size(46, 30),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
            textStyle: theme.textTheme.labelMedium?.copyWith(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          onPressed: () {
            if (!selected) onChanged(depth);
          },
          child: Text(label),
        ),
      );
    }

    // Keep full-height touch targets around the compact visual track.
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          top: 5,
          bottom: 5,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: dark ? cs.surfaceContainerLow : cs.secondaryContainer,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: cs.outlineVariant),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              segment(false, tr(context, '白模', 'Model')),
              segment(true, tr(context, '深度', 'Depth')),
            ],
          ),
        ),
      ],
    );
  }
}
