import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/identity.dart';
import '../core/lang.dart';
import '../core/store.dart';
import '../gallery/creative.dart';
import 'directory.dart';

class CreativeEditor extends StatefulWidget {
  const CreativeEditor({
    super.key,
    required this.store,
    required this.section,
    required this.onSection,
  });
  final IrisStore store;
  final SettingsSection section;
  final ValueChanged<SettingsSection> onSection;
  @override
  State<CreativeEditor> createState() => _CreativeEditorState();
}

class _CreativeEditorState extends State<CreativeEditor> {
  final name = TextEditingController(), body = TextEditingController();
  final form = GlobalKey<FormState>();
  final scroll = ScrollController();
  final bodyFocus = FocusNode();
  late CreativeSettings config;
  CreativeEntry? original;
  String? confirmation;
  bool loaded = false, failed = false, busy = false, confirming = false;
  bool get templates => widget.section == SettingsSection.templates;
  List<CreativeEntry> get entries =>
      templates ? config.templates : config.styles;
  bool get dirty =>
      loaded &&
      (name.text != (original?.name ?? '') ||
          body.text != (original?.text ?? ''));
  String t(String zh, String en) => tr(context, zh, en);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    body.dispose();
    scroll.dispose();
    bodyFocus.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      config = await CreativeSettings.load(widget.store);
      if (!mounted) return;
      loaded = true;
      select(templates ? config.current : entries.firstOrNull);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void select(CreativeEntry? entry) {
    FocusManager.instance.primaryFocus?.unfocus();
    form.currentState?.reset();
    setState(() {
      original = entry;
      confirmation = null;
      name.text = entry?.name ?? '';
      body.text = entry?.text ?? (templates ? config.defaultBody : '');
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<bool> ask(String title, String detail, String action) async {
    if (confirming) return false;
    confirming = true;
    try {
      return await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Text(title),
              content: Text(detail),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(t('取消', 'Cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(action),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      confirming = false;
    }
  }

  Future<void> leave(VoidCallback action) async {
    if (busy || confirming) return;
    if (dirty &&
        !await ask(
          t('放弃更改？', 'Discard changes?'),
          t('未保存的编辑将丢失。', 'Unsaved edits will be lost.'),
          t('放弃', 'Discard'),
        )) {
      return;
    }
    if (mounted) action();
  }

  void back() => leave(() => Navigator.pop(context));

  Future<void> persist({bool activate = false, bool remove = false}) async {
    if (busy) return;
    if (remove) {
      if (!await ask(
            t('删除此项？', 'Delete this entry?'),
            t(
              '不会改变已有草稿或历史对话。',
              'Existing drafts and conversations will not change.',
            ),
            t('删除', 'Delete'),
          ) ||
          !mounted) {
        return;
      }
    } else if (form.currentState?.validate() != true) {
      return;
    }
    setState(() => busy = true);
    try {
      // Edit a copy: a failed local transaction must leave the form retryable.
      final next = CreativeSettings(
        [...config.templates],
        [...config.styles],
        config.active,
        config.defaultBody,
      );
      final list = templates ? next.templates : next.styles;
      final entry = CreativeEntry(
        original?.id ?? newId(),
        name.text.trim(),
        body.text.trim(),
      );
      final index = list.indexWhere((e) => e.id == entry.id);
      if (remove) {
        list.removeAt(index);
        if (templates && entry.id == next.active) next.active = list.first.id;
      } else {
        if (index < 0) {
          list.add(entry);
        } else {
          list[index] = entry;
        }
        if (activate) next.active = entry.id;
      }
      await next.save(widget.store);
      if (!mounted) return;
      config = next;
      select(remove ? (templates ? config.current : list.firstOrNull) : entry);
      confirmation = remove ? t('已删除', 'Deleted') : t('已保存', 'Saved');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              t(
                '保存失败，请检查输入和可用空间后重试。',
                'Check your input and free space, then retry.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
    child: PopScope(
      canPop: !dirty && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: back),
          title: Text(t('设置', 'Settings')),
        ),
        body: SafeArea(
          top: false,
          child: SettingsDirectory(
            section: widget.section,
            onChange: (section) {
              if (section != widget.section) {
                leave(() => widget.onSection(section));
              }
            },
            child: failed
                ? Center(
                    child: TextButton(
                      onPressed: () {
                        setState(() => failed = false);
                        load();
                      },
                      child: Text(t('加载失败，点击重试', 'Could not load. Retry')),
                    ),
                  )
                : !loaded
                ? const Center(child: CircularProgressIndicator())
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: editor(),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );

  Widget editor() {
    final current = original;
    final canDelete = current != null && (!templates || entries.length > 1);
    final active = templates && current?.id == config.active;
    final limit = templates ? 6000 : 1200;
    return Column(
      children: [
        Expanded(
          child: Form(
            key: form,
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: IrisEyebrow(
                        templates ? t('模板', 'TEMPLATES') : t('画风', 'STYLES'),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: busy || entries.length >= 24
                          ? null
                          : () => leave(() => select(null)),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(t('新建', 'New')),
                    ),
                  ],
                ),
                if (entries.isNotEmpty)
                  PaperPanel(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          dropdownColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainer,
                          value: current?.id,
                          hint: Text(t('新建', 'New')),
                          items: [
                            for (final entry in entries)
                              DropdownMenuItem(
                                value: entry.id,
                                child: Text(
                                  '${templates && config.active == entry.id ? '✓  ' : ''}${entry.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (id) {
                                  if (id != null && id != current?.id) {
                                    leave(
                                      () => select(
                                        entries.firstWhere((e) => e.id == id),
                                      ),
                                    );
                                  }
                                },
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                TextFormField(
                  key: const ValueKey('creative-name'),
                  controller: name,
                  enabled: !busy,
                  maxLength: 60,
                  onChanged: (_) => setState(() {}),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? t('请输入名称', 'Enter a name')
                      : null,
                  decoration: InputDecoration(labelText: t('名称', 'Name')),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('creative-text'),
                  controller: body,
                  focusNode: bodyFocus,
                  enabled: !busy,
                  maxLength: limit,
                  minLines: templates ? 7 : 4,
                  maxLines: 14,
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    if ((v ?? '').trim().isEmpty) {
                      return t('请输入内容', 'Enter text');
                    }
                    if (templates && !validTemplate(v!)) {
                      return t(
                        '占位符无效或未闭合，请参照下方示例。',
                        'Invalid or unclosed placeholder. See examples below.',
                      );
                    }
                    return null;
                  },
                  decoration: InputDecoration(
                    alignLabelWithHint: true,
                    errorMaxLines: 3,
                    labelText: templates
                        ? t('提示词内容', 'Prompt text')
                        : t('画风描述', 'Style description'),
                  ),
                ),
                if (templates) placeholders(),
                if (canDelete)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: busy ? null : () => persist(remove: true),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: Text(
                        templates
                            ? t('删除模板', 'Delete template')
                            : t('删除画风', 'Delete style'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: OverflowBar(
            spacing: 8,
            alignment: MainAxisAlignment.end,
            children: [
              if (templates && !active)
                OutlinedButton(
                  onPressed: busy ? null : () => persist(activate: true),
                  child: Text(t('保存并启用', 'Save & activate')),
                ),
              if (active) Text(t('当前模板', 'Active template')),
              FilledButton(
                key: const ValueKey('creative-save'),
                onPressed: busy || !dirty ? null : () => persist(),
                child: Text(
                  !dirty && confirmation != null
                      ? confirmation!
                      : t('保存', 'Save'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget placeholders() => PaperPanel(
    child: ExpansionTile(
      title: Text(t('可用占位符', 'Placeholders')),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t(
            '点击插入到光标位置。未选项留空，固定文字和数量请在创作台调整。',
            'Tap to insert. Missing values are blank. Adjust fixed wording and counts in Studio.',
          ),
        ),
        const SizedBox(height: 10),
        SelectableText(
          t(
            r'姿势：按照${pose.image}摆姿势（${pose.instruction}）。',
            r'Pose: follow ${pose.image} (${pose.instruction}).',
          ),
        ),
        Text(
          t('→ 姿势：按照图2摆姿势（前倾・手扶膝 · 正面）。', '→ Pose: follow 图2 (前倾・手扶膝 · 正面).'),
          style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          children: [
            for (final group in templateFields.entries)
              for (final key in group.value)
                Builder(
                  builder: (ctx) {
                    final token = '\${${group.key}.$key}';
                    return ActionChip(
                      label: Text(token),
                      onPressed: busy
                          ? null
                          : () {
                              final selection = body.selection;
                              final start = selection.isValid
                                  ? selection.start
                                  : body.text.length;
                              final end = selection.isValid
                                  ? selection.end
                                  : start;
                              final updated = body.text.replaceRange(
                                start,
                                end,
                                token,
                              );
                              if (updated.length > 6000) return;
                              setState(
                                () => body.value = TextEditingValue(
                                  text: updated,
                                  selection: TextSelection.collapsed(
                                    offset: start + token.length,
                                  ),
                                ),
                              );
                              bodyFocus.requestFocus();
                            },
                    );
                  },
                ),
          ],
        ),
      ],
    ),
  );
}
