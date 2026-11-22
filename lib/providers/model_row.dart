part of 'providers.dart';

class _ModelRow extends StatelessWidget {
  const _ModelRow({
    required this.id,
    required this.label,
    required this.edit,
    required this.remove,
  });
  final String id, label;
  final VoidCallback? edit, remove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final radius = BorderRadius.circular(12);
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: tr(context, '编辑 $id 的显示名称', 'Edit display name for $id'),
              child: InkWell(
                key: ValueKey('model-edit-$id'),
                onTap: edit,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          color: colors.surfaceContainerHigh,
                        ),
                        child: Icon(
                          Icons.image_outlined,
                          size: 19,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              id,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                            Text(
                              label.isNotEmpty
                                  ? label
                                  : tr(context, '设置显示名称', 'Set display name'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                tr(context, '图像', 'Image'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
          IconButton(
            key: ValueKey('model-remove-$id'),
            tooltip: tr(context, '移除 $id', 'Remove $id'),
            onPressed: remove,
            icon: const Icon(Icons.delete_outline, size: 19),
          ),
        ],
      ),
    );
  }
}

Future<String?> _editModelLabel(
  BuildContext context,
  String id,
  String previous,
) {
  var name = previous;
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(tr(ctx, '模型显示名称', 'Model display name')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(id, style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('model-label-input'),
              initialValue: previous,
              autofocus: true,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: tr(ctx, '显示名称（可选）', 'Display name (optional)'),
              ),
              onChanged: (v) => name = v,
              onFieldSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr(ctx, '取消', 'Cancel')),
        ),
        FilledButton(
          key: const ValueKey('model-label-apply'),
          onPressed: () => Navigator.pop(ctx, name.trim()),
          child: Text(tr(ctx, '确定', 'Apply')),
        ),
      ],
    ),
  );
}
