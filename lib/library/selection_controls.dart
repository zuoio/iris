part of 'library.dart';

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.count, required this.onDelete});

  final int count;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.start,
              spacing: 16,
              overflowSpacing: 8,
              children: [
                Text(
                  count == 0
                      ? tr(context, '请选择作品', 'Select artworks')
                      : tr(context, '已选 $count 张', '$count selected'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                FilledButton(
                  onPressed: count > 0 ? onDelete : null,
                  style: FilledButton.styleFrom(
                    foregroundColor: colors.onError,
                    backgroundColor: colors.error,
                    minimumSize: const Size(64, 48),
                  ),
                  child: Text(tr(context, '删除所选', 'Delete selected')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionOverlay extends StatelessWidget {
  const _SelectionOverlay({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = colors.onSurface;
    final paper = colors.surface;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: selected ? Border.all(color: ink, width: 3) : null,
          ),
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? ink : paper,
                  border: Border.all(color: selected ? paper : ink, width: 2),
                ),
                child: selected
                    ? Icon(Icons.check, size: 16, color: paper)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
