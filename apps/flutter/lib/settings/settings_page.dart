import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../core/runtime.dart';
import '../core/identity.dart';
import '../core/lang.dart';
import '../l10n/strings.dart';
import 'creative_editor.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.runtime, this.leading});
  final Widget? leading;
  final IrisRuntime runtime;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Future<int> _usage;
  bool _working = false;
  Future<int> _storageBytes() async {
    final media = widget.runtime.media;
    var bytes = await media.usageBytes();
    // SQLite journal files can disappear between listing and stat.
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final stat = await File('${media.root.path}/iris.sqlite$suffix').stat();
      if (stat.type == FileSystemEntityType.file) bytes += stat.size;
    }
    return bytes;
  }

  @override
  void initState() {
    super.initState();
    _usage = _storageBytes();
  }

  Future<void> _perform(
    Future<void> Function() op, {
    bool cache = false,
  }) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await op();
      if (cache && mounted) {
        setState(() => _usage = _storageBytes());
        _message(Strings.of(context).cacheDone);
      }
    } catch (_) {
      if (mounted) _message(Strings.of(context).operationFailed);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _toggleSensitive(bool enabled) async {
    if (enabled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(tr(ctx, '显示敏感素材？', 'Show sensitive materials?')),
          content: Text(
            tr(
              ctx,
              '素材图库将显示仅限成人查看的姿势和服饰。请确认你已年满 18 岁。',
              'The gallery will include poses and outfits intended for adults. Please confirm you are at least 18 years old.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(ctx, '取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(ctx, '我已满 18 岁', 'I am 18 or older')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _perform(
      () => widget.runtime.preferences.setShowSensitiveMaterials(enabled),
    );
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> _choose<T>(
    String title,
    Map<T, String> items,
    T active,
    Future<void> Function(T) save,
  ) async {
    final value = await showModalBottomSheet<T>(
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(title, style: Theme.of(ctx).textTheme.titleLarge),
          ),
          for (final pair in items.entries)
            ListTile(
              title: Text(pair.value),
              selected: pair.key == active,
              trailing: pair.key == active ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, pair.key),
            ),
        ],
      ),
    );
    if (value != null && mounted) await _perform(() => save(value));
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context), prefs = widget.runtime.preferences;
    final themes = {
      ThemeMode.system: t.system,
      ThemeMode.light: t.light,
      ThemeMode.dark: t.dark,
    };
    final languages = {'system': t.system, 'zh': '简体中文', 'en': 'English'};
    return Scaffold(
      appBar: AppBar(leading: widget.leading, title: Text(t.settings)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                PaperPanel(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.hub_outlined),
                        title: Text(t.providers),
                        subtitle: Text(t.providersHint),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.goNamed('providers'),
                      ),
                      for (final section in CreativeSection.values) ...[
                        const Divider(indent: 52),
                        ListTile(
                          leading: Icon(section.icon),
                          title: Text(section.title(context)),
                          subtitle: Text(switch (section) {
                            CreativeSection.templates => tr(
                              context,
                              '编辑并启用图库提示词模板',
                              'Edit and activate gallery templates',
                            ),
                            CreativeSection.styles => tr(
                              context,
                              '管理画风名称和描述',
                              'Manage style names and descriptions',
                            ),
                          }),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.goNamed(section.name),
                        ),
                      ],
                      const Divider(indent: 52),
                      SwitchListTile(
                        key: const ValueKey('show-sensitive-materials'),
                        secondary: Icon(
                          prefs.showSensitiveMaterials
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        title: Text(
                          tr(context, '显示敏感素材', 'Show sensitive materials'),
                        ),
                        subtitle: Text(
                          tr(
                            context,
                            '素材图库中的 18+ 姿势和服饰',
                            '18+ gallery poses and outfits',
                          ),
                        ),
                        value: prefs.showSensitiveMaterials,
                        onChanged: _working ? null : _toggleSensitive,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 23),
                IrisEyebrow(tr(context, '外观与语言', 'APPEARANCE & LANGUAGE')),
                const SizedBox(height: 8),
                PaperPanel(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.brightness_6_outlined),
                        title: Text(t.appearance),
                        subtitle: Text(themes[prefs.mode]!),
                        onTap: _working
                            ? null
                            : () => _choose(
                                t.appearance,
                                themes,
                                prefs.mode,
                                prefs.setAppearance,
                              ),
                      ),
                      const Divider(indent: 52),
                      ListTile(
                        leading: const Icon(Icons.translate),
                        title: Text(t.language),
                        subtitle: Text(languages[prefs.language]!),
                        onTap: _working
                            ? null
                            : () => _choose(
                                t.language,
                                languages,
                                prefs.language,
                                prefs.setLanguage,
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 23),
                IrisEyebrow(tr(context, '本机数据', 'LOCAL DATA')),
                const SizedBox(height: 8),
                PaperPanel(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.storage_outlined),
                        title: Text(t.storage),
                        subtitle: FutureBuilder<int>(
                          future: _usage,
                          builder: (ctx, s) {
                            if (s.hasError) return Text(t.operationFailed);
                            if (!s.hasData) return const Text('…');
                            final n = NumberFormat.decimalPatternDigits(
                              locale: t.localeName,
                              decimalDigits: 1,
                            );
                            return Text(
                              '${n.format(s.data! / (1024 * 1024))} MiB',
                            );
                          },
                        ),
                        onTap: () => setState(() => _usage = _storageBytes()),
                      ),
                      const Divider(indent: 52),
                      ListTile(
                        leading: const Icon(Icons.cleaning_services_outlined),
                        title: Text(t.clearCache),
                        subtitle: Text(t.cacheHint),
                        enabled: !_working,
                        onTap: () => _perform(
                          widget.runtime.media.clearCache,
                          cache: true,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 3),
                  leading: const Icon(Icons.lock_outline),
                  title: Text(t.privacy),
                  subtitle: Text(t.privacyText),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
