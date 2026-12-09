part of 'page.dart';

class _BatchPager extends StatefulWidget {
  const _BatchPager({
    required this.page,
    required this.batch,
    required this.items,
    required this.renderItem,
  });
  final _StudioPageState page;
  final StudioRow batch;
  final List<StudioRow> items;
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

    Widget arrow({required bool up}) {
      final target = index + (up ? -1 : 1);
      final enabled = target >= 0 && target < items.length;
      return IconButton(
        key: ValueKey(up ? 'batch-prev-$batchId' : 'batch-next-$batchId'),
        tooltip: up
            ? page.l('上一张', 'Previous image')
            : page.l('下一张', 'Next image'),
        onPressed: enabled ? () => show(target) : null,
        style: _railButtonStyle(34),
        icon: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.surfaceContainerLowest,
            border: Border.all(color: colors.outlineVariant),
          ),
          child: SizedBox.square(
            dimension: 24,
            child: Icon(
              up
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 17,
              color: enabled ? colors.onSurfaceVariant : theme.disabledColor,
            ),
          ),
        ),
      );
    }

    Widget indicator(int i) {
      final row = items[i];
      final state = page.c.visibleStatus(row);
      // Match Web's macaron state colors; the tooltip names the state as well.
      final (label, fill) = switch (state) {
        'queued' => (page.l('排队中', 'Queued'), const Color(0xffd9d2c6)),
        'sending' ||
        'downloading' ||
        'saving' => (page.l('处理中', 'In progress'), const Color(0xfff2d98a)),
        'success' when page.c.store.get('images', row['id']) != null => (
          page.l('已完成', 'Complete'),
          const Color(0xff9ed8b8),
        ),
        'success' => (page.l('已移除', 'Removed'), const Color(0xffd9d2c6)),
        _ => (page.l('未完成', 'Needs attention'), const Color(0xfff2a9ab)),
      };
      final selected = i == index;
      return Semantics(
        selected: selected,
        child: IconButton(
          key: ValueKey('batch-item-${row['id']}'),
          tooltip: '${i + 1} / ${items.length} · $label',
          onPressed: () => show(i),
          style: _railButtonStyle(24),
          icon: Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: selected
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.surfaceContainerLowest,
                    border: Border.all(
                      color: colors.onSurface.withValues(alpha: .26),
                    ),
                  )
                : null,
            child: SizedBox.square(
              dimension: selected ? 11.2 : 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fill,
                  border: Border.all(
                    color: const Color(0xff1a1814)
                        .withValues(alpha: selected ? .10 : .06),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    const gap = 6.0, railWidth = 44.0;
    return LayoutBuilder(
      builder: (_, box) {
        final imageLane = (box.maxWidth - gap - railWidth).clamp(
          0.0,
          box.maxWidth,
        );
        return Align(
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: imageLane),
                child: widget.renderItem(items[index], imageLane),
              ),
              const SizedBox(width: gap),
              SizedBox(
                key: ValueKey('batch-rail-$batchId'),
                width: railWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    arrow(up: true),
                    for (var i = 0; i < items.length; i++) indicator(i),
                    arrow(up: false),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Compact the vertical gaps without narrowing the touch targets.
  ButtonStyle _railButtonStyle(double height) => IconButton.styleFrom(
    minimumSize: Size(44, height),
    fixedSize: Size(44, height),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: EdgeInsets.zero,
  );
}
