import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/identity.dart';
import '../core/lang.dart';
import '../core/store.dart';
import '../gallery/creative.dart';

part 'creative_pickers.dart';

enum CreativeSection {
  templates(Icons.text_snippet_outlined, '提示词模板', 'Prompt templates'),
  styles(Icons.palette_outlined, '画风预设', 'Style presets');

  const CreativeSection(this.icon, this.zh, this.en);
  final IconData icon;
  final String zh, en;
  String title(BuildContext context) => tr(context, zh, en);
}

class CreativeEditor extends StatefulWidget {
  const CreativeEditor({super.key, required this.store, required this.section});
  final IrisStore store;
  final CreativeSection section;
  @override
  State<CreativeEditor> createState() => _CreativeEditorState();
}

class _CreativeEditorState extends State<CreativeEditor> {
  final name = TextEditingController();
  late final TextEditingController body = templates
      ? _PromptController()
      : TextEditingController();
  final form = GlobalKey<FormState>();
  final scroll = ScrollController();
  final bodyFocus = FocusNode();
  late CreativeSettings config;
  CreativeEntry? original;
  String? confirmation;
  bool loaded = false, failed = false, busy = false, confirming = false;
  bool get templates => widget.section == CreativeSection.templates;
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
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(widget.section.title(context)),
          ),
          actions: [
            if (loaded)
              TextButton.icon(
                onPressed: busy || entries.length >= 24 || original == null
                    ? null
                    : () => leave(() => select(null)),
                icon: const Icon(Icons.add, size: 18),
                label: Text(t('新建', 'New')),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          top: false,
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
  );

  bool get active => templates && original?.id == config.active;
  bool get canDelete => original != null && (!templates || entries.length > 1);

  Widget editor() {
    final theme = Theme.of(context), cs = theme.colorScheme;
    return Column(
      children: [
        Expanded(
          child: Form(
            key: form,
            child: SingleChildScrollView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    templates
                        ? t(
                            '从图库进入创作台时，自动填入当前模板。',
                            'The active template fills new drafts from Materials.',
                          )
                        : t(
                            '在素材图库选择画风，描述会加入本次提示词。',
                            'Choose a style in Materials to add it to your prompt.',
                          ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  namePanel(),
                  const SizedBox(height: 14),
                  contentPanel(),
                ],
              ),
            ),
          ),
        ),
        actionBar(),
      ],
    );
  }

  InputDecoration editorDecoration(String hint, {bool title = false}) =>
      InputDecoration(
        hintText: hint,
        hintMaxLines: title ? 1 : 3,
        errorMaxLines: 3,
        counterText: '',
        isDense: true,
        filled: false,
        contentPadding: title
            ? const EdgeInsets.only(top: 7, bottom: 4)
            : EdgeInsets.zero,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      );

  Widget namePanel() {
    final theme = Theme.of(context), cs = theme.colorScheme;
    final label = templates
        ? t('模板名称', 'Template name')
        : t('画风名称', 'Style name');
    return PaperPanel(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Icon(widget.section.icon, size: 16, color: cs.tertiary),
                    Flexible(
                      child: Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                Semantics(
                  label: label,
                  child: TextFormField(
                    key: const ValueKey('creative-name'),
                    controller: name,
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    enabled: !busy,
                    maxLength: 60,
                    textInputAction: TextInputAction.next,
                    onFieldSubmitted: (_) => bodyFocus.requestFocus(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                    onChanged: changed,
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? t('请输入名称', 'Enter a name')
                        : null,
                    decoration: editorDecoration(
                      t('输入名称', 'Enter a name'),
                      title: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (entries.length > 1 ||
              (original == null && entries.isNotEmpty)) ...[
            const SizedBox(width: 8),
            TextButton.icon(
              key: const ValueKey('creative-switch'),
              onPressed: busy ? null : choose,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                backgroundColor: cs.surfaceContainerHigh,
                minimumSize: const Size(0, 36),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.expand_more, size: 17),
              label: Text(t('切换', 'Switch')),
            ),
          ],
        ],
      ),
    );
  }

  void changed(String _) => setState(() => confirmation = null);

  Widget contentPanel() {
    final theme = Theme.of(context), cs = theme.colorScheme;
    final label = templates
        ? t('提示词内容', 'Prompt text')
        : t('画风描述', 'Style description');
    final limit = templates ? 6000 : 1200;
    return PaperPanel(
      raised: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (templates)
                    TextButton.icon(
                      key: const ValueKey('creative-insert'),
                      onPressed: busy ? null : insertPlaceholder,
                      style: TextButton.styleFrom(
                        foregroundColor: cs.tertiary,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        textStyle: theme.textTheme.labelMedium,
                      ),
                      icon: const Icon(Icons.data_object, size: 17),
                      label: Text(t('插入占位符', 'Insert field')),
                    ),
                ],
              ),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Semantics(
              label: label,
              child: TextFormField(
                key: const ValueKey('creative-text'),
                controller: body,
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                focusNode: bodyFocus,
                enabled: !busy,
                maxLength: limit,
                minLines: templates ? 9 : 6,
                maxLines: 22,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontSize: 15,
                  height: 1.65,
                ),
                onChanged: changed,
                validator: (v) {
                  if ((v ?? '').trim().isEmpty) return t('请输入内容', 'Enter text');
                  if (templates && !validTemplate(v!)) {
                    return t(
                      '占位符无效或未闭合，请查看「插入占位符」。',
                      'Invalid or unclosed placeholder. See Insert field.',
                    );
                  }
                  return null;
                },
                decoration: editorDecoration(
                  templates
                      ? t('写下创作要求…', 'Describe the image…')
                      : t(
                          '描述色调、光线、质感和画面风格…',
                          'Describe the colors, lighting, texture and mood…',
                        ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Row(
              children: [
                if (active) ...[
                  Icon(
                    Icons.check_circle_outline,
                    size: 16,
                    color: cs.tertiary,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      t('当前模板', 'Active template'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.tertiary,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                Text(
                  '${body.text.length} / $limit',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget actionBar() {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Row(
            spacing: 10,
            children: [
              if (canDelete)
                IconButton(
                  tooltip: templates
                      ? t('删除模板', 'Delete template')
                      : t('删除画风', 'Delete style'),
                  onPressed: busy ? null : () => persist(remove: true),
                  color: cs.onSurfaceVariant,
                  icon: const Icon(Icons.delete_outline),
                ),
              if (templates && !active)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: busy || !dirty ? null : () => persist(),
                  child: Text(confirmation ?? t('保存', 'Save')),
                ),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('creative-save'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: busy
                      ? null
                      : templates && !active
                      ? () => persist(activate: true)
                      : dirty
                      ? () => persist()
                      : null,
                  child: Text(
                    templates && !active
                        ? t('保存并启用', 'Save & activate')
                        : confirmation ?? t('保存', 'Save'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> choose() async {
    FocusScope.of(context).unfocus();
    final picked = await showModalBottomSheet<CreativeEntry>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (ctx) => _EntryPicker(
        title: templates
            ? t('切换模板', 'Choose template')
            : t('切换画风', 'Choose style'),
        entries: entries,
        selected: original,
        activeId: templates ? config.active : null,
      ),
    );
    if (mounted && picked != null && picked != original) {
      await leave(() => select(picked));
    }
  }

  Future<void> insertPlaceholder() async {
    final selection = body.selection;
    FocusScope.of(context).unfocus();
    final token = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => const _PlaceholderPicker(),
    );
    if (!mounted || token == null) return;
    final start = selection.isValid ? selection.start : body.text.length;
    final end = selection.isValid ? selection.end : start;
    final updated = body.text.replaceRange(start, end, token);
    if (updated.length > 6000) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              '内容超出上限，请缩短后再插入。',
              'Shorten the prompt before inserting a field.',
            ),
          ),
        ),
      );
      return;
    }
    body.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    changed(updated);
    bodyFocus.requestFocus();
  }
}

class _PromptController extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // Let the platform manage composition underlines during IME input.
    if (withComposing &&
        value.isComposingRangeValid &&
        !value.composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final accent = style?.copyWith(
      color: Theme.of(context).colorScheme.tertiary,
      fontWeight: FontWeight.w600,
    );
    final spans = <TextSpan>[];
    var start = 0;
    for (final token in templateTokens(text)) {
      if (token.start > start) {
        spans.add(TextSpan(text: text.substring(start, token.start)));
      }
      spans.add(TextSpan(text: token[0], style: accent));
      start = token.end;
    }
    spans.add(TextSpan(text: text.substring(start)));
    return TextSpan(style: style, children: spans);
  }
}
