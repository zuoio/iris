part of 'library.dart';

class _BrowseControls extends StatelessWidget {
  const _BrowseControls({
    super.key,
    required this.search,
    required this.favorites,
    required this.oldest,
    required this.total,
    required this.count,
    required this.onSearch,
    required this.onFavorites,
    required this.onOldest,
  });
  final TextEditingController search;
  final bool favorites, oldest;
  final int total, count;
  final VoidCallback onSearch;
  final ValueChanged<bool> onFavorites, onOldest;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cs = theme.colorScheme;
    String t(String zh, String en) => tr(context, zh, en);
    String order(bool v) =>
        v ? t('最早在前', 'Oldest first') : t('最新在前', 'Newest first');
    final filtering = favorites || search.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: search,
            onChanged: (_) => onSearch(),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: t('搜索作品', 'Search artworks'),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: t('清除搜索', 'Clear search'),
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        search.clear();
                        onSearch();
                      },
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Wrap(
                spacing: 4,
                children: [
                  for (final fav in [false, true])
                    Semantics(
                      selected: favorites == fav,
                      child: TextButton(
                        onPressed: () => onFavorites(fav),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: favorites == fav
                              ? cs.onSurface
                              : Colors.transparent,
                          foregroundColor: favorites == fav
                              ? cs.surface
                              : cs.onSurfaceVariant,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          fav
                              ? t('收藏', 'Favorites only')
                              : t('全部作品', 'All artworks'),
                        ),
                      ),
                    ),
                ],
              ),
              PopupMenuButton<bool>(
                key: const ValueKey('library-sort'),
                tooltip: t('按创建时间排序', 'Sort by creation time'),
                initialValue: oldest,
                onSelected: onOldest,
                itemBuilder: (_) => [
                  for (final v in [false, true])
                    CheckedPopupMenuItem(
                      value: v,
                      checked: oldest == v,
                      child: Text(order(v)),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(order(oldest), style: theme.textTheme.labelMedium),
                      const SizedBox(width: 3),
                      const Icon(Icons.expand_more, size: 16),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            filtering
                ? t(
                    '显示 $count / $total 张作品',
                    'Showing $count of $total artworks',
                  )
                : t('$total 张作品 · 保存在本机', '$total artworks · On this device'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
