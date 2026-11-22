import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../studio/controller.dart';
import 'identity.dart';
import 'lang.dart';

class SidebarButton extends StatelessWidget {
  const SidebarButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('sidebar-open'),
    tooltip: tr(context, '展开侧边栏', 'Open sidebar'),
    onPressed: onPressed,
    icon: const Icon(Icons.menu),
  );
}

class IrisSidebar extends StatelessWidget {
  const IrisSidebar({
    super.key,
    required this.studio,
    required this.index,
    required this.onClose,
    required this.onDestination,
    required this.onHistory,
  });
  final StudioController studio;
  final int index;
  final VoidCallback onClose;
  final ValueChanged<int> onDestination;
  final ValueChanged<String> onHistory;

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context), colors = Theme.of(context).colorScheme;
    final destinations = [
      ('nav-studio', t.studio, Icons.edit_outlined),
      ('nav-library', t.library, Icons.photo_library_outlined),
      ('nav-settings', t.settings, Icons.tune),
    ];
    return Drawer(
      backgroundColor: colors.surface,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
              child: Row(
                children: [
                  const IrisMark(size: 30),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Iris',
                      style: TextStyle(fontFamily: 'Instrument', fontSize: 32),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('sidebar-close'),
                    tooltip: tr(context, '收起侧边栏', 'Close sidebar'),
                    icon: const Icon(Icons.close),
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: studio,
                builder: (ctx, _) {
                  final rows = studio.history,
                      loc = MaterialLocalizations.of(ctx);
                  return CustomScrollView(
                    slivers: [
                      SliverList.list(
                        children: [
                          for (final (i, d) in destinations.indexed)
                            ListTile(
                              key: ValueKey(d.$1),
                              selected: index == i,
                              selectedTileColor: colors.secondaryContainer,
                              leading: Icon(d.$3),
                              title: Text(d.$2),
                              onTap: () => onDestination(i),
                            ),
                          const Divider(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 21, 16, 8),
                            child: Semantics(
                              header: true,
                              child: IrisEyebrow(
                                tr(ctx, '历史任务', 'TASK HISTORY'),
                              ),
                            ),
                          ),
                          if (rows.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 8,
                              ),
                              child: Text(
                                tr(
                                  ctx,
                                  '开始创作后，会话会显示在这里。',
                                  'Your sessions appear here after you start creating.',
                                ),
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                      SliverList.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, i) {
                          final row = rows[i], id = row['id'] as String;
                          final date = DateTime.fromMillisecondsSinceEpoch(
                            row['updatedAt'] as int,
                          );
                          return ListTile(
                            key: ValueKey('history-$id'),
                            selected: index == 0 && studio.activeId == id,
                            selectedColor: colors.tertiary,
                            leading: const Icon(
                              Icons.chat_bubble_outline,
                              size: 18,
                            ),
                            title: Text(
                              row['title'] as String,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${loc.formatMediumDate(date)} · ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                            ),
                            onTap: () => onHistory(id),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
