import 'package:material_ui/material_ui.dart';

import '../core/lang.dart';

enum SettingsSection {
  providers(Icons.hub_outlined, '模型供应商', 'Providers'),
  templates(Icons.text_snippet_outlined, '提示词模板', 'Prompt templates'),
  styles(Icons.palette_outlined, '画风预设', 'Style presets');

  const SettingsSection(this.icon, this.zh, this.en);
  final IconData icon;
  final String zh, en;
  String title(BuildContext ctx) => tr(ctx, zh, en);
}

class SettingsDirectory extends StatelessWidget {
  const SettingsDirectory({
    super.key,
    required this.section,
    required this.onChange,
    required this.child,
  });
  final SettingsSection section;
  final ValueChanged<SettingsSection>? onChange;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (onChange == null) return child;
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (ctx, size) {
        if (size.maxWidth >= 760) {
          return Row(
            children: [
              SizedBox(
                width: 210,
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    for (final entry in SettingsSection.values)
                      ListTile(
                        leading: Icon(entry.icon),
                        title: Text(entry.title(context)),
                        selected: entry == section,
                        selectedTileColor: colors.secondaryContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onTap: () => onChange!(entry),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: child),
            ],
          );
        }
        return Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                spacing: 8,
                children: [
                  for (final entry in SettingsSection.values)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(entry.title(context)),
                      selected: entry == section,
                      onSelected: (_) => onChange!(entry),
                    ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        );
      },
    );
  }
}
