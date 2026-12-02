part of 'sidebar.dart';

class _HistoryTile extends StatefulWidget {
  const _HistoryTile({
    super.key,
    required this.title,
    required this.timestamp,
    required this.selected,
    required this.onOpen,
    required this.onActions,
  });

  final String title, timestamp;
  final bool selected;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onActions;

  @override
  State<_HistoryTile> createState() => _HistoryTileState();
}

class _HistoryTileState extends State<_HistoryTile> {
  Offset? _touch;

  void _actions() {
    // Keyboard and assistive technology activate the menu without a pointer.
    final box = context.findRenderObject() as RenderBox;
    widget.onActions(_touch ?? box.localToGlobal(box.size.center(Offset.zero)));
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f10, shift: true): _actions,
      const SingleActivator(LogicalKeyboardKey.contextMenu): _actions,
    },
    child: Listener(
      onPointerDown: (e) => _touch = e.position,
      onPointerUp: (_) => _touch = null,
      onPointerCancel: (_) => _touch = null,
      child: Semantics(
        onLongPressHint: tr(context, '显示会话操作', 'show session actions'),
        child: ListTile(
          selected: widget.selected,
          selectedColor: Theme.of(context).colorScheme.tertiary,
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(widget.timestamp),
          onTap: widget.onOpen,
          onLongPress: _actions,
        ),
      ),
    ),
  );
}

enum _SessionAction { rename, delete }

Future<void> _showSessionActions(
  BuildContext context,
  StudioController studio,
  String id,
  String title,
  Offset globalPoint,
) async {
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
  final point = overlay.globalToLocal(globalPoint);
  final action = await showMenu<_SessionAction>(
    context: context,
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    semanticLabel: tr(context, '会话操作', 'Session actions'),
    position: RelativeRect.fromSize(point & Size.zero, overlay.size),
    items: [
      PopupMenuItem(
        key: const ValueKey('history-action-rename'),
        value: _SessionAction.rename,
        child: Row(
          children: [
            const Icon(Icons.edit_outlined, size: 19),
            const SizedBox(width: 12),
            Text(tr(context, '重命名', 'Rename')),
          ],
        ),
      ),
      PopupMenuItem(
        key: const ValueKey('history-action-delete'),
        value: _SessionAction.delete,
        child: Row(
          children: [
            Icon(
              Icons.delete_outline,
              size: 19,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 12),
            Text(
              tr(context, '删除', 'Delete'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ),
      ),
    ],
  );
  if (action == null || !context.mounted) return;
  try {
    switch (action) {
      case _SessionAction.rename:
        final name = await askSessionTitle(context, title);
        if (name != null) await studio.rename(id, name);
      case _SessionAction.delete:
        final confirmed = await confirmSessionRemoval(context, title);
        if (confirmed == true) await studio.deleteSession(id);
    }
  } catch (e) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('history-action-error'),
        scrollable: true,
        title: Text(tr(ctx, '会话操作未完成', 'Session action not completed')),
        content: Text(
          e is StudioError
              ? tr(ctx, e.zh, e.en)
              : tr(ctx, '请检查本机存储空间后重试。', 'Check local storage and try again.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr(ctx, '关闭', 'Close')),
          ),
        ],
      ),
    );
  }
}
