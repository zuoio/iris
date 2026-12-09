part of 'page.dart';

class _BatchPager extends StatefulWidget {
  const _BatchPager({
    required this.page,
    required this.batch,
    required this.items,
    required this.width,
    required this.renderItem,
  });
  final _StudioPageState page;
  final StudioRow batch;
  final List<StudioRow> items;
  final double width;
  final Widget Function(StudioRow row, double width) renderItem;

  @override
  State<_BatchPager> createState() => _BatchPagerState();
}

class _BatchPagerState extends State<_BatchPager> {
  late String _shownId = widget.items.first['id'] as String;

  @override
  void didUpdateWidget(_BatchPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A sibling can finish late; don't replace the item the user is viewing.
    if (!widget.items.any((item) => item['id'] == _shownId)) {
      final previous = oldWidget.items.indexWhere(
        (item) => item['id'] == _shownId,
      );
      _shownId =
          widget.items[previous.clamp(0, widget.items.length - 1)]['id']
              as String;
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items, page = widget.page;
    final index = items.indexWhere((item) => item['id'] == _shownId);
    final batchId = widget.batch['id'];
    final theme = Theme.of(context), colors = theme.colorScheme;
    void show(int i) => setState(() => _shownId = items[i]['id'] as String);
    Widget indicator(int i) {
      final row = items[i];
      final state = page.c.visibleStatus(row);
      final (label, icon, color) = switch (state) {
        'queued' => (
          page.l('排队中', 'Queued'),
          Icons.circle_outlined,
          colors.onSurfaceVariant,
        ),
        'sending' || 'downloading' || 'saving' => (
          page.l('处理中', 'In progress'),
          Icons.timelapse_rounded,
          colors.tertiary,
        ),
        'success' when page.c.store.get('images', row['id']) != null => (
          page.l('已完成', 'Complete'),
          Icons.circle,
          colors.primary,
        ),
        'success' => (
          page.l('已移除', 'Removed'),
          Icons.remove_circle_outline,
          colors.onSurfaceVariant,
        ),
        _ => (
          page.l('未完成', 'Needs attention'),
          Icons.error_outline_rounded,
          colors.error,
        ),
      };
      return Semantics(
        selected: i == index,
        child: IconButton(
          key: ValueKey('batch-item-${row['id']}'),
          tooltip: '${i + 1} / ${items.length} · $label',
          onPressed: () => show(i),
          icon: Container(
            width: 27,
            height: 27,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i == index ? colors.surfaceContainerHighest : null,
              border: i == index ? Border.all(color: colors.outline) : null,
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: color, size: 14),
          ),
        ),
      );
    }

    const railWidth = 44.0, gap = 4.0;
    final width = widget.width.clamp(
      0.0,
      476 + _actionRailWidth + railWidth + gap,
    );
    final bodyWidth = (width - railWidth - gap).clamp(0.0, width);
    return SizedBox(
      width: width,
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: widget.renderItem(items[index], bodyWidth),
            ),
          ),
          const SizedBox(width: gap),
          SizedBox(
            key: ValueKey('batch-rail-$batchId'),
            width: railWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton.outlined(
                  key: ValueKey('batch-prev-$batchId'),
                  tooltip: page.l('上一张', 'Previous image'),
                  onPressed: index > 0 ? () => show(index - 1) : null,
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
                for (var i = 0; i < items.length; i++) indicator(i),
                IconButton.outlined(
                  key: ValueKey('batch-next-$batchId'),
                  tooltip: page.l('下一张', 'Next image'),
                  onPressed: index + 1 < items.length
                      ? () => show(index + 1)
                      : null,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
