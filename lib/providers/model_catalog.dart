part of 'providers.dart';

/// Discovery only updates the form after an explicit selection, never the store.
Future<List<String>?> _pickDiscoveredModels(
  BuildContext context,
  List<String> ids,
  Set<String> configured,
) => Navigator.of(context).push<List<String>>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => _ModelCatalog(ids: ids, configured: configured),
  ),
);

class _ModelCatalog extends StatefulWidget {
  const _ModelCatalog({required this.ids, required this.configured});
  final List<String> ids;
  final Set<String> configured;
  @override
  State<_ModelCatalog> createState() => _ModelCatalogState();
}

class _ModelCatalogState extends State<_ModelCatalog> {
  final selected = <String>{};
  String query = '';
  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => tr(context, zh, en);
    final capacity = 30 - widget.configured.length;
    final shown = query.isEmpty
        ? widget.ids
        : widget.ids.where((id) => id.toLowerCase().contains(query)).toList();
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(t('选择要添加的模型', 'Choose models'))),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: TextField(
                    key: const ValueKey('model-search'),
                    onChanged: (v) =>
                        setState(() => query = v.trim().toLowerCase()),
                    decoration: InputDecoration(
                      labelText: t('搜索模型 ID', 'Search model IDs'),
                      prefixIcon: const Icon(Icons.search),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Text(
                    t(
                      '共 ${widget.ids.length} 个候选模型。请仅添加供应商支持生图的模型。',
                      '${widget.ids.length} available. Only add models your provider supports for Images.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
                const Divider(),
                Expanded(
                  child: shown.isEmpty
                      ? Center(child: Text(t('没有匹配的模型', 'No matching models')))
                      : ListView.builder(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final id = shown[i],
                                existing = widget.configured.contains(id),
                                checked = selected.contains(id);
                            return CheckboxListTile(
                              key: ValueKey('candidate-$id'),
                              value: existing || checked,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(id),
                              subtitle: existing
                                  ? Text(t('已在列表中', 'Already configured'))
                                  : null,
                              onChanged:
                                  existing ||
                                      (!checked && selected.length >= capacity)
                                  ? null
                                  : (_) => setState(() {
                                      if (!selected.remove(id)) {
                                        selected.add(id);
                                      }
                                    }),
                            );
                          },
                        ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          t(
                            '已选 ${selected.length} / $capacity',
                            'Selected ${selected.length} / $capacity',
                          ),
                        ),
                      ),
                      FilledButton(
                        key: const ValueKey('model-import-apply'),
                        onPressed: selected.isEmpty
                            ? null
                            : () => Navigator.pop(context, selected.toList()),
                        child: Text(t('添加所选', 'Add selected')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
