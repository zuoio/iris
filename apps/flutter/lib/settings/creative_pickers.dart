part of 'creative_editor.dart';

class _EditorSheet extends StatelessWidget {
  const _EditorSheet({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .72,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
              children: children,
            ),
          ),
        ],
      ),
    ),
  );
}

class _EntryPicker extends StatelessWidget {
  const _EntryPicker({
    required this.title,
    required this.entries,
    required this.selected,
    required this.activeId,
  });
  final String title;
  final List<CreativeEntry> entries;
  final CreativeEntry? selected;
  final String? activeId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cs = theme.colorScheme;
    return _EditorSheet(
      title: title,
      children: [
        for (final entry in entries)
          ListTile(
            selected: entry == selected,
            selectedTileColor: cs.tertiaryContainer,
            selectedColor: cs.tertiary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 6,
            ),
            title: Row(
              spacing: 8,
              children: [
                Flexible(
                  child: Text(
                    entry.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (activeId == entry.id)
                  Text(
                    tr(context, '使用中', 'Active'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.tertiary,
                    ),
                  ),
              ],
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                entry.text.replaceAll('\n', ' '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1.5,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            trailing: entry == selected
                ? const Icon(Icons.check, size: 20)
                : null,
            onTap: () => Navigator.pop(context, entry),
          ),
      ],
    );
  }
}

class _PlaceholderPicker extends StatelessWidget {
  const _PlaceholderPicker();
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cs = theme.colorScheme;
    String t(String zh, String en) => tr(context, zh, en);
    final labels = {
      'person': t('人物', 'Person'),
      'pose': t('姿势', 'Pose'),
      'costume': t('服饰', 'Outfit'),
      'style': t('画风', 'Style'),
      'recipe': t('特殊规则', 'Special rules'),
    };
    return _EditorSheet(
      title: t('插入占位符', 'Insert field'),
      children: [
        PaperPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                t(
                  r'姿势：按照${pose.image}摆姿势（${pose.instruction}）。',
                  r'Pose: follow ${pose.image} (${pose.instruction}).',
                ),
              ),
              Text(
                t(
                  '→ 姿势：按照图2摆姿势（前倾・手扶膝 · 正面）。',
                  '→ Pose: follow 图2 (前倾・手扶膝 · 正面).',
                ),
                style: TextStyle(color: cs.tertiary),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Text(
            t(
              '点击插入到光标位置。未选素材的字段将留空，固定文字和数量请在创作台调整。',
              'Tap to insert at the cursor. Missing values are blank. Adjust fixed text and counts in Studio.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ),
        for (final group in templateFields.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 18, 4, 4),
            child: Text(
              labels[group.key]!,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final field in group.value)
                fieldChip(context, '\${${group.key}.$field}'),
            ],
          ),
        ],
      ],
    );
  }

  Widget fieldChip(BuildContext context, String token) => ActionChip(
    label: Text(token),
    onPressed: () => Navigator.pop(context, token),
  );
}
