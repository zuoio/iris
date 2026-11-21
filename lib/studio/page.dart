import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/lang.dart';
import '../library/library.dart';
import '../providers/providers.dart' show providerMessage;
import 'controller.dart';
import 'dimensions.dart';

part 'conversation.dart';
part 'options.dart';

class StudioPage extends StatefulWidget {
  const StudioPage({super.key, required this.controller});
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

  void _change() {
    if (mounted) setState(_sync);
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
            '仅替换提示词和参考图，不更改创作参数。',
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
    return Scaffold(
      appBar: AppBar(
        title: Text(
          title ?? l('创作台', 'Studio'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: l('最近创作', 'Session history'),
            onPressed: () => _history(this),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: l('新建创作', 'New session'),
            onPressed: () => guard(() => c.openSession(null)),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView.builder(
          controller: scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: batches.length + 2,
          itemBuilder: (ctx, i) {
            if (i == 0) {
              return batches.isEmpty ? _intro() : const SizedBox.shrink();
            }
            if (i == batches.length + 1) return _composer();
            final b = batches[i - 1];
            return _Batch(key: ValueKey(b['id']), page: this, batch: b);
          },
        ),
      ),
    );
  }

  Widget _intro() => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l('从一个想法开始', 'Start with an idea'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          l(
            '描述你想看到的画面，或选择一个灵感。',
            'Describe the image you have in mind, or try an inspiration.',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final p in _presets)
              ActionChip(
                label: Text(l(p.$1, p.$2)),
                onPressed: c.hasRecovery ? null : () => preset(l(p.$3, p.$4)),
              ),
          ],
        ),
      ],
    ),
  );
  Widget _composer() {
    final s = c.settings, refs = c.references;
    final busy = c.busy(c.activeId),
        editable = !busy && !c.hasRecovery && !submitting;
    final cs = Theme.of(context).colorScheme;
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
                      '有一份未发送的新创作草稿。',
                      'You have an unsent draft from a new session.',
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
        if (s['model'] == null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l('暂无可用模型', 'No models available')),
            subtitle: Text(
              l('添加或启用供应商后即可生成。', 'Add or enable a provider to generate.'),
            ),
            trailing: IconButton(
              tooltip: l('配置供应商', 'Configure providers'),
              onPressed: () => context.push('/settings/providers'),
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
        TextField(
          controller: text,
          focusNode: focus,
          minLines: 3,
          maxLines: 8,
          enabled: editable,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          onChanged: (v) => guard(() => c.setPrompt(v)),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            alignLabelWithHint: true,
            labelText: l('提示词', 'Prompt'),
            hintText: l(
              '描述主体、光线和构图…',
              'Describe the subject, light, and composition…',
            ),
            errorText: text.text.length > 32000
                ? l('超过 32,000 个 UTF-16 单元', 'Over 32,000 UTF-16 units')
                : null,
          ),
        ),
        if (refs.isNotEmpty)
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (var i = 0; i < refs.length; i++)
                _refChip(
                  this,
                  refs[i],
                  i,
                  editable ? () => guard(() => c.removeRef(i)) : null,
                ),
            ],
          ),
        Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.add_photo_alternate_outlined),
              onPressed: editable && !picking && refs.length < 4 ? pick : null,
              label: Text(
                l('参考图 ${refs.length}/4', 'References ${refs.length}/4'),
              ),
            ),
            TextButton.icon(
              onPressed: editable ? () => _options(this) : null,
              icon: const Icon(Icons.tune),
              label: Text(l('创作参数', 'Settings')),
            ),
            if (editable && (text.text.isNotEmpty || refs.isNotEmpty))
              IconButton(
                tooltip: l('丢弃草稿', 'Discard draft'),
                onPressed: () => _discard(this),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            [
              if (s['providerId'] != null)
                c.providers.entries
                    .firstWhere((p) => p.id == s['providerId'])
                    .name,
              if (s['model'] != null) s['model'],
              s['ratio'],
              studioSize(s['ratio'], s['resolution']),
              _quality(context, s['quality']),
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        FilledButton.icon(
          onPressed:
              editable &&
                  !picking &&
                  s['model'] != null &&
                  text.text.trim().isNotEmpty &&
                  text.text.length <= 32000
              ? send
              : null,
          icon: const Icon(Icons.arrow_upward),
          label: Text(
            busy
                ? l('本会话正在处理', 'Session in progress')
                : l('生成 ${s['count']} 张', 'Generate ${s['count']}'),
          ),
        ),
      ],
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
