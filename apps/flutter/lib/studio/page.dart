import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/lang.dart';
import '../core/identity.dart';
import '../core/session_dialogs.dart';
import '../library/library.dart';
import '../providers/providers.dart' show ProviderDiagnostic, providerMessage;
import 'controller.dart';
import 'dimensions.dart';

part 'conversation.dart';
part 'conversation_header.dart';
part 'generation_preview.dart';
part 'generation_failure.dart';
part 'reply_layout.dart';
part 'result_artwork.dart';
part 'batch_pager.dart';
part 'options.dart';
part 'reference_strip.dart';

class StudioPage extends StatefulWidget {
  const StudioPage({super.key, required this.controller, this.menuButton});
  final Widget? menuButton;
  final StudioController controller;
  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  StudioController get c => widget.controller;
  final text = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  int version = -1;
  bool picking = false, submitting = false;
  String l(String zh, String en) => tr(context, zh, en);
  @override
  void initState() {
    super.initState();
    _displayedSession = c.activeId;
    c.addListener(_change);
    _sync();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (c.batches.isNotEmpty) _toEditor();
        _lostPicker();
      }
    });
  }

  @override
  void didUpdateWidget(StudioPage old) {
    super.didUpdateWidget(old);
    if (old.controller != c) {
      old.controller.removeListener(_change);
      c.addListener(_change);
      version = -1;
      _sync();
    }
  }

  @override
  void dispose() {
    c.removeListener(_change);
    text.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _sync() {
    if (version != c.editorVersion) {
      version = c.editorVersion;
      text.value = TextEditingValue(
        text: c.prompt,
        selection: TextSelection.collapsed(offset: c.prompt.length),
      );
    }
  }

  late String _displayedSession;

  void _change() {
    if (!mounted) return;
    if (_displayedSession != c.activeId) {
      _displayedSession = c.activeId;
      _toEditor();
    }
    setState(_sync);
  }

  void _toEditor() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      final msg = e is MediaException
          ? l(e.zh, e.en)
          : _error(
              context,
              e is StudioError
                  ? e.code
                  : e is PlatformException
                  ? 'picker'
                  : 'storage',
            );
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<bool> ask(String title, String detail, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l('取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> _lostPicker() async {
    final controller = c;
    if (controller.checkedPicker) return;
    controller.checkedPicker = true;
    final token = controller.pendingPickerToken;
    if (!Platform.isAndroid) {
      if (token != null) await guard(() => controller.cancelPicker(token));
      return;
    }
    setState(() => picking = true);
    try {
      await guard(() async {
        late final LostDataResponse lost;
        try {
          lost = await ImagePicker().retrieveLostData();
          if (lost.exception != null) throw const StudioError('picker');
        } catch (_) {
          await controller.cancelPicker(token);
          throw const StudioError('picker');
        }
        await controller.finishPicker(token, [
          for (final file in lost.files ?? <XFile>[]) File(file.path),
        ]);
      });
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> pick() async {
    if (picking) return;
    final controller = c;
    focus.unfocus();
    setState(() => picking = true);
    try {
      await guard(() async {
        final token = await controller.beginPicker();
        late final List<XFile> files;
        try {
          files = await ImagePicker().pickMultiImage();
        } catch (_) {
          await controller.cancelPicker(token);
          rethrow;
        }
        await controller.finishPicker(token, [
          for (final file in files) File(file.path),
        ]);
      });
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> send() async {
    if (submitting) return;
    final value = text.text, target = c.activeId;
    setState(() => submitting = true);
    try {
      await guard(() async {
        await c.setPrompt(value);
        if (c.activeId != target) throw const StudioError('draftChanged');
        await c.submit();
        if (!mounted) return;
        focus.unfocus();
        _toEditor();
      });
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> preset(String value) async {
    if (text.text.isNotEmpty &&
        !await ask(
          l('添加到提示词？', 'Append inspiration?'),
          l(
            '保留原文，将灵感追加到末尾。',
            'Your original text stays; the inspiration is added at the end.',
          ),
          l('追加', 'Append'),
        )) {
      return;
    }
    await guard(() async {
      await c.setPrompt(
        text.text.isEmpty ? value : '${text.text}\n$value',
        refreshText: true,
      );
      if (mounted) {
        focus.requestFocus();
        _toEditor();
      }
    });
  }

  Future<void> reset(StudioRow batch) async {
    if ((text.text.isNotEmpty || c.references.isNotEmpty) &&
        !await ask(
          l('替换当前草稿？', 'Replace current draft?'),
          l(
            '仅替换提示词和参考图，不更改画布设置。',
            'Replace text and references, keeping your settings.',
          ),
          l('替换', 'Replace'),
        )) {
      return;
    }
    await guard(() async {
      await c.resetFrom(batch);
      if (mounted) {
        focus.requestFocus();
        _toEditor();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = c.store.get('sessions', c.activeId)?['title'] as String?;
    final batches = c.batches;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 58,
        leadingWidth: 54,
        leading:
            widget.menuButton ??
            const Padding(
              padding: EdgeInsets.only(left: 18),
              child: Center(child: IrisMark(size: 34)),
            ),
        titleSpacing: 9,
        title: title == null
            ? Row(
                children: [
                  const Text(
                    'Iris',
                    style: TextStyle(
                      fontFamily: 'Instrument',
                      fontSize: 32,
                      height: 1,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      l('图像工作室', 'Image Studio'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              )
            : Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: l('最近创作', 'Session history'),
            onPressed: () => _history(this),
            icon: const Icon(Icons.history, size: 21),
          ),
          IconButton(
            tooltip: l('新建创作', 'New session'),
            onPressed: () => guard(() => c.openSession(null)),
            icon: const Icon(Icons.add, size: 23),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (ctx, box) {
            // Keep the field in one subtree as the IME resizes the window.
            // On very short screens the dock can scroll without dropping focus.
            final notices =
                c.notice != null ||
                c.hasRecovery ||
                c.recoveredAttachments.isNotEmpty;
            final feed = ListView.builder(
              controller: scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              itemCount: batches.length + 2,
              itemBuilder: (ctx, i) {
                Widget child;
                if (i == 0) {
                  child = batches.isEmpty
                      ? _intro()
                      : const SizedBox(height: 14);
                } else if (i <= batches.length) {
                  final batch = batches[i - 1];
                  child = _Batch(
                    key: ValueKey(batch['id']),
                    page: this,
                    batch: batch,
                  );
                } else {
                  child = notices ? _notices() : const SizedBox.shrink();
                }
                return Align(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: child,
                  ),
                );
              },
            );
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(.10, -.66),
                  radius: .92,
                  colors: [
                    Color.alphaBlend(
                      cs.tertiary.withValues(alpha: .048),
                      cs.surface,
                    ),
                    cs.surface,
                  ],
                ),
              ),
              child: Column(
                children: [
                  Expanded(child: feed),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 3, 12, 9),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 720,
                        maxHeight: (box.maxHeight - 12).clamp(
                          0.0,
                          box.maxHeight < 330
                              ? box.maxHeight * .90
                              : box.maxHeight *
                                    (c.references.isNotEmpty &&
                                            box.maxHeight < 610
                                        ? .72
                                        : .65),
                        ),
                      ),
                      child: SingleChildScrollView(child: _composer()),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _intro() {
    final cs = Theme.of(context).colorScheme,
        zh = Localizations.localeOf(context).languageCode == 'zh';
    const scenes = [
      ('雾中的湖畔木屋', 'Cabin in the mist'),
      ('香水与石材', 'Perfume on stone'),
      ('未来城市信使', 'A city courier'),
      ('日式茶室一隅', 'A quiet tea room'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 16),
      child: Column(
        children: [
          const IrisEyebrow('AI IMAGE STUDIO', pill: true),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: l('描述你脑海里的\n', 'Describe your\n'),
                    style: TextStyle(
                      fontSize: zh ? 37 : 42,
                      fontWeight: FontWeight.w700,
                      letterSpacing: zh ? -1.8 : -2.4,
                      height: 1.12,
                    ),
                  ),
                  TextSpan(
                    text: l('画面。', 'vision.'),
                    style: TextStyle(
                      fontFamily: zh ? 'IrisEditorialHan' : 'Instrument',
                      fontSize: zh ? 46 : 54,
                      height: 1.06,
                      fontStyle: zh ? FontStyle.normal : FontStyle.italic,
                      color: cs.tertiary,
                    ),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 13),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              l(
                '把场景、光线和质感讲给我听。也可以添加参考图，让结果更接近想象。',
                'Describe the scene, the light and the texture. Add a reference to bring it closer to what you imagine.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: cs.onSurfaceVariant,
                fontSize: 13,
                height: 1.65,
              ),
            ),
          ),
          if (c.settings['model'] == null) ...[
            const SizedBox(height: 20),
            Material(
              color: cs.tertiaryContainer,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: cs.tertiary.withValues(alpha: .22)),
                borderRadius: BorderRadius.circular(13),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.goNamed('providers'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.tune, size: 19, color: cs.tertiary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l('配置模型供应商', 'Connect a model provider'),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              l(
                                '添加图像服务与模型后即可开始生成',
                                'Add an image endpoint and model to get started',
                              ),
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.north_east, size: 16, color: cs.tertiary),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (ctx, box) {
              final columns =
                  box.maxWidth < 295 ||
                      MediaQuery.textScalerOf(ctx).scale(14) > 23
                  ? 1
                  : 2;
              final width = (box.maxWidth - (columns - 1) * 9) / columns;
              return Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  for (var i = 0; i < _presets.length; i++)
                    SizedBox(
                      width: width,
                      child: Material(
                        color: cs.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                          side: BorderSide(color: cs.outlineVariant),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: c.hasRecovery
                              ? null
                              : () => preset(l(_presets[i].$3, _presets[i].$4)),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        l(_presets[i].$1, _presets[i].$2),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          letterSpacing: .4,
                                          fontWeight: FontWeight.w700,
                                          color: cs.tertiary,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.north_east,
                                      size: 14,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  l(scenes[i].$1, scenes[i].$2),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            l(
              '文生图   ·   参考图编辑   ·   最高 4K',
              'Text to image   ·   Reference edits   ·   Up to 4K',
            ),
            style: TextStyle(
              color: cs.onSurfaceVariant,
              fontSize: 10,
              letterSpacing: .45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _notices() {
    final refs = c.references;
    final editable = !c.hasRecovery && !submitting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.notice != null)
          ListTile(
            title: Text(_error(context, c.notice!)),
            trailing: IconButton(
              tooltip: l('关闭', 'Dismiss'),
              onPressed: c.clearNotice,
              icon: const Icon(Icons.close),
            ),
          ),
        if (c.hasRecovery)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l(
                      '发现一份无法确认归属的旧草稿。',
                      'An older draft could not be matched to its original session.',
                    ),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => guard(c.restoreDraft),
                        child: Text(l('恢复草稿', 'Restore draft')),
                      ),
                      TextButton(
                        onPressed: () => _discard(this),
                        child: Text(l('丢弃并重新开始', 'Discard and start fresh')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (c.recoveredAttachments.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l(
                      '找回 ${c.recoveredAttachments.length} 张选择器附件',
                      'Recovered ${c.recoveredAttachments.length} picker attachments',
                    ),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: editable && refs.length < 4
                            ? () => guard(c.acceptPickerResult)
                            : null,
                        child: Text(l('添加到此草稿', 'Add to this draft')),
                      ),
                      TextButton(
                        onPressed: () => guard(() async {
                          if (await ask(
                            l('丢弃附件？', 'Discard attachments?'),
                            l('不会更改其他草稿。', 'Other drafts are not changed.'),
                            l('丢弃', 'Discard'),
                          )) {
                            await c.discardPickerResult();
                          }
                        }),
                        child: Text(l('丢弃', 'Discard')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _composer() {
    final s = c.settings,
        refs = c.references,
        cs = Theme.of(context).colorScheme;
    final editable = !c.hasRecovery && !submitting;
    final sendLabel = l('生成 ${s['count']} 张', 'Generate ${s['count']}');
    final canSend =
        editable &&
        !picking &&
        !c.hasPendingGallery &&
        s['model'] != null &&
        text.text.trim().isNotEmpty &&
        text.text.length <= 32000;
    final model = s['model'] as String?;
    final provider = c.providers.entries
        .where((v) => v.id == s['providerId'])
        .firstOrNull;
    final modelLabel = model == null
        ? l('选择模型', 'Select model')
        : provider?.labelFor(model) ?? model;
    final addLabel = l('添加参考图（0/4）', 'Add references (0/4)');
    final actionStyle = IconButton.styleFrom(
      minimumSize: const Size(52, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    return PaperPanel(
      raised: true,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (refs.isNotEmpty)
            _referenceStrip(this, editable: editable && !picking),
          SingleChildScrollView(
            key: const PageStorageKey('studio-parameter-strip'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _ParameterChip(
                  key: const ValueKey('studio-model'),
                  label: l('模型', 'Model'),
                  value: modelLabel,
                  description: [
                    l('模型', 'Model'),
                    ?provider?.name,
                    modelLabel,
                  ].join(' · '),
                  onTap: editable ? () => _selectModel(this) : null,
                ),
                for (final (key, label, value) in [
                  ('ratio', l('比例', 'Ratio'), '${s['ratio']}'),
                  (
                    'resolution',
                    l('分辨率', 'Resolution'),
                    '${s['resolution']}'.toUpperCase(),
                  ),
                  (
                    'quality',
                    l('质量', 'Quality'),
                    _quality(context, s['quality']),
                  ),
                  ('count', l('张数', 'Batch'), '${s['count']}'),
                ])
                  _ParameterChip(
                    key: ValueKey('studio-$key'),
                    label: label,
                    value: value,
                    onTap: editable ? () => _options(this, section: key) : null,
                  ),
              ],
            ),
          ),
          const Divider(),
          Semantics(
            label: l('提示词', 'Prompt'),
            child: TextField(
              key: const ValueKey('studio-prompt'),
              controller: text,
              focusNode: focus,
              minLines: 4,
              maxLines: 8,
              enabled: editable,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              onChanged: (v) => guard(() => c.setPrompt(v)),
              style: const TextStyle(fontSize: 15, height: 1.45),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.fromLTRB(5, 8, 5, 4),
                hintText: l(
                  '描述画面、光线、构图与质感…',
                  'Describe the scene, light and texture…',
                ),
                errorText: text.text.length > 32000
                    ? l('提示词超过 32,000 字', 'Prompt exceeds 32,000 units')
                    : null,
              ),
            ),
          ),
          Row(
            children: [
              if (refs.isEmpty)
                IconButton.outlined(
                  style: actionStyle,
                  tooltip: addLabel,
                  onPressed: editable && !picking ? pick : null,
                  icon: const Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 20,
                  ),
                ),
              if (refs.isEmpty) const SizedBox(width: 6),
              IconButton.outlined(
                style: actionStyle,
                tooltip: l('重置输入', 'Reset input'),
                onPressed: editable && (text.text.isNotEmpty || refs.isNotEmpty)
                    ? () => _discard(this)
                    : null,
                icon: const Icon(Icons.restart_alt, size: 21),
              ),
              const Spacer(),
              IconButton.filled(
                key: const ValueKey('studio-send'),
                tooltip: sendLabel,
                onPressed: canSend ? send : null,
                style: IconButton.styleFrom(
                  disabledForegroundColor: cs.onSurfaceVariant,
                  disabledBackgroundColor: cs.surfaceContainerHigh,
                ).merge(actionStyle),
                icon: const Icon(Icons.arrow_upward, size: 21),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ParameterChip extends StatelessWidget {
  const _ParameterChip({
    super.key,
    required this.label,
    required this.value,
    this.description,
    required this.onTap,
  });
  final String label, value;
  final String? description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: description ?? '$label · $value',
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            backgroundColor: cs.surfaceContainerLow,
            foregroundColor: cs.onSurface,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            minimumSize: const Size(44, 34),
            tapTargetSize: MaterialTapTargetSize.padded,
            side: BorderSide(color: cs.outlineVariant),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              const Icon(Icons.expand_more, size: 14),
            ],
          ),
        ),
      ),
    );
  }
}

final _presets = [
  (
    '电影氛围',
    'Cinematic scene',
    '清晨薄雾中的湖边木屋，光线从松林间缓慢穿入，低饱和冷色调，35mm 胶片质感，电影静帧，细腻的空气透视',
    'A lakeside cabin in early mist, light filtering through pines, muted cool tones, 35mm film, a cinematic still with delicate atmospheric perspective',
  ),
  (
    '产品摄影',
    'Product study',
    '一瓶木质调香水安静地放在浅米色石材上，清晨侧光，极简产品摄影，柔和阴影，高级哑光质感，干净背景',
    'A bottle of woody perfume on pale beige stone, morning side light, minimalist product photography, soft shadows, refined matte textures and a clean background',
  ),
  (
    '角色设定',
    'Character design',
    '一位穿着银灰色风衣的未来城市信使，全身角色设定，冷静的站姿，干净浅灰背景，高级时装概念设计，细节清晰',
    'A future city courier in a silver-gray trench coat, full-length character concept, composed stance, clean gray background, detailed high-fashion design',
  ),
  (
    '室内空间',
    'Quiet interiors',
    '安静的日式茶室，和纸窗透入柔和晨光，原木与亚麻材质，一杯热茶，留白构图，极简建筑摄影，克制而温暖',
    'A quiet Japanese tea room with soft morning light through washi screens, raw wood and linen, hot tea, negative space, restrained and warm architectural photography',
  ),
];
