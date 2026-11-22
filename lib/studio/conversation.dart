part of 'page.dart';

class _Batch extends StatefulWidget {
  const _Batch({super.key, required this.page, required this.batch});
  final _StudioPageState page;
  final StudioRow batch;
  @override
  State<_Batch> createState() => _BatchState();
}

class _BatchState extends State<_Batch> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final p = widget.page, c = p.c, b = widget.batch;
    final refs = studioRefs(b), rows = c.items(b['id']);
    final ids = [
      for (final r in rows)
        if (c.status(r) == 'success' && c.store.get('images', r['id']) != null)
          r['id'] as String,
    ];
    final prompt = b['prompt'] as String,
        isLong = prompt.length > 240 || '\n'.allMatches(prompt).length > 5;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.l('你', 'You'),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    prompt,
                    maxLines: isLong && !expanded ? 5 : null,
                    overflow: isLong && !expanded
                        ? TextOverflow.ellipsis
                        : null,
                  ),
                  if (isLong)
                    TextButton(
                      onPressed: () => setState(() => expanded = !expanded),
                      child: Text(
                        expanded
                            ? p.l('收起', 'Collapse')
                            : p.l('展开全文', 'Read more'),
                      ),
                    ),
                  if (refs.isNotEmpty)
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (var i = 0; i < refs.length; i++)
                          _historyReference(p, refs[i], i),
                      ],
                    ),
                  Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: () => p.guard(() async {
                          await Clipboard.setData(ClipboardData(text: prompt));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  p.l('已复制完整提示词', 'Full prompt copied'),
                                ),
                              ),
                            );
                          }
                        }),
                        icon: const Icon(Icons.copy),
                        label: Text(p.l('复制', 'Copy')),
                      ),
                      TextButton.icon(
                        onPressed: c.busy(c.activeId) || c.hasRecovery
                            ? null
                            : () => p.reset(b),
                        icon: const Icon(Icons.replay),
                        label: Text(p.l('重置', 'Reuse prompt')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
            child: Row(
              children: [
                const IrisMark(size: 24),
                const SizedBox(width: 8),
                const Text(
                  'Iris',
                  style: TextStyle(fontFamily: 'Instrument', fontSize: 24),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    "${b['providerName']} / ${b['model']}",
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              '${p.l('请求', 'Requested')} ${b['size']} · ${b['ratio']} · ${(b['resolution'] as String).toUpperCase()} · ${_quality(context, b['quality'])}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _tile(p, row, ids),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(_StudioPageState p, StudioRow row, List<String> ids) {
    final c = p.c, id = row['id'] as String, state = c.visibleStatus(row);
    final image = c.store.get('images', id);
    if (state == 'success' && image != null) {
      final width = 164 * (image['width'] as num) / (image['height'] as num);
      final index = ids.indexOf(id);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: width,
            height: 164,
            child: InkWell(
              onTap: () => showArtwork(context, c.library, ids, index),
              child: _thumb(
                p,
                image,
                p.l(
                  '打开第 ${row['index'] + 1} 张原图',
                  'Open full image ${row['index'] + 1}',
                ),
                width: width,
                height: 164,
              ),
            ),
          ),
          Text('${image['width']} × ${image['height']}'),
          Wrap(
            children: [
              IconButton(
                tooltip: image['favorite'] == true
                    ? p.l('取消收藏', 'Remove favorite')
                    : p.l('收藏', 'Favorite'),
                onPressed: () => p.guard(
                  () => c.library.favorite(id, image['favorite'] != true),
                ),
                icon: Icon(
                  image['favorite'] == true
                      ? Icons.favorite
                      : Icons.favorite_border,
                ),
              ),
              IconButton(
                tooltip: p.l('用作参考图', 'Use as reference'),
                onPressed: c.busy(c.activeId) || c.hasRecovery
                    ? null
                    : () => p.guard(() async {
                        await c.useReference(
                          await c.library.artworkReference(id),
                        );
                        p._toEditor();
                      }),
                icon: const Icon(Icons.add_photo_alternate_outlined),
              ),
            ],
          ),
        ],
      );
    }
    final label = switch (state) {
      'queued' => p.l('排队中', 'Queued'),
      'sending' => p.l('生成中', 'Generating'),
      'saving' => p.l('正在保存', 'Saving'),
      'downloading' => p.l('正在下载', 'Downloading'),
      'success' => p.l('作品已移除', 'Artwork removed'),
      'notSent' => p.l('未发送', 'Not sent'),
      'uncertain' => p.l('结果未确认', 'Result unconfirmed'),
      'resultLost' => p.l('未能取回结果', 'Result unavailable'),
      'saveFailed' => p.l('保存失败', 'Save failed'),
      'downloadFailed' => p.l('下载失败', 'Download failed'),
      _ => p.l('生成失败', 'Generation failed'),
    };
    final canRetry = {
      'notSent',
      'failed',
      'uncertain',
      'resultLost',
    }.contains(state);
    return Container(
      width: 210,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '#${(row['index'] as int) + 1} · $label',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (state == 'sending' && row['startedAt'] is int)
            _Elapsed(started: row['startedAt']),
          if (row['error'] is String) Text(_error(context, row['error'])),
          if (canRetry)
            TextButton(
              onPressed: () => p.guard(() async {
                final risk = state == 'uncertain' || state == 'resultLost';
                if (risk &&
                    !await p.ask(
                      p.l('重新发送生成请求？', 'Send another generation request?'),
                      p.l(
                        '供应商可能已计费。重新生成可能产生第二笔费用。',
                        'The provider may have billed the first request. Generating again could incur a second charge.',
                      ),
                      p.l('确认重新生成', 'Generate again'),
                    )) {
                  return;
                }
                await c.retry(id, confirmBilling: risk);
              }),
              child: Text(
                state == 'notSent'
                    ? p.l('发送此项', 'Send this item')
                    : p.l('重试此项', 'Retry this item'),
              ),
            ),
          if (state == 'saveFailed' || state == 'downloadFailed')
            TextButton(
              onPressed: () => p.guard(
                () => state == 'saveFailed'
                    ? c.retrySave(id)
                    : c.retryDownload(id),
              ),
              child: Text(
                state == 'saveFailed'
                    ? p.l('仅重试本地保存', 'Retry local save only')
                    : p.l('仅重试下载', 'Retry download only'),
              ),
            ),
        ],
      ),
    );
  }
}

class _Elapsed extends StatefulWidget {
  const _Elapsed({required this.started});
  final int started;
  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sec =
        ((DateTime.now().millisecondsSinceEpoch - widget.started) ~/ 1000)
            .clamp(0, 1 << 52);
    return Text(tr(context, '已用 $sec 秒', '$sec s elapsed'));
  }
}

Widget _historyReference(_StudioPageState p, StudioRow ref, int index) =>
    Tooltip(
      message: p.l('预览参考图 ${index + 1}', 'Preview reference ${index + 1}'),
      child: Material(
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _previewReference(p, ref, index),
          child: _thumb(
            p,
            ref,
            p.l('参考图 ${index + 1}', 'Reference ${index + 1}'),
            width: 54,
            height: 54,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
Widget _thumb(
  _StudioPageState p,
  StudioRow ref,
  String label, {
  required double width,
  required double height,
  BoxFit fit = BoxFit.contain,
}) => _StudioThumbnail(
  fit: fit,
  key: ValueKey(ref['path']),
  library: p.c.library,
  path: ref['path'],
  width: width,
  height: height,
  label: label,
);

class _StudioThumbnail extends StatefulWidget {
  const _StudioThumbnail({
    super.key,
    required this.fit,
    required this.library,
    required this.path,
    required this.width,
    required this.height,
    required this.label,
  });
  final BoxFit fit;
  final MediaLibrary library;
  final String path, label;
  final double width, height;
  @override
  State<_StudioThumbnail> createState() => _StudioThumbnailState();
}

class _StudioThumbnailState extends State<_StudioThumbnail> {
  late Future<File> file = widget.library.thumbnail(widget.path);
  @override
  void didUpdateWidget(_StudioThumbnail old) {
    super.didUpdateWidget(old);
    if (widget.library != old.library || widget.path != old.path) {
      file = widget.library.thumbnail(widget.path);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: FutureBuilder<File>(
      future: file,
      builder: (ctx, snap) {
        Widget unavailable() => Icon(
          Icons.broken_image_outlined,
          semanticLabel: tr(ctx, '图片不可用', 'Image unavailable'),
        );
        if (snap.hasError) return unavailable();
        if (!snap.hasData) return const SizedBox.shrink();
        return Image.file(
          snap.data!,
          fit: widget.fit,
          semanticLabel: widget.label,
          errorBuilder: (_, _, _) => unavailable(),
        );
      },
    ),
  );
}

Future<void> _history(_StudioPageState p) async {
  p.focus.unfocus();
  await Navigator.of(p.context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      builder: (ctx) => Scaffold(
        appBar: AppBar(title: Text(p.l('最近创作', 'Session history'))),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: p.c,
            builder: (ctx, _) {
              final rows = p.c.history;
              final orphans = p.c.store
                  .all('items')
                  .where(
                    (r) =>
                        p.c.store.get('sessions', r['sessionId']) == null &&
                        {
                          'saveFailed',
                          'downloadFailed',
                        }.contains(p.c.status(r)),
                  )
                  .toList();
              if (rows.isEmpty && orphans.isEmpty) {
                return Center(
                  child: Text(
                    p.l('已提交的创作会显示在这里。', 'Submitted sessions appear here.'),
                  ),
                );
              }
              return ListView.builder(
                itemCount: rows.length + orphans.length,
                itemBuilder: (ctx, i) {
                  if (i >= rows.length) {
                    final row = orphans[i - rows.length];
                    final save = p.c.status(row) == 'saveFailed';
                    return ListTile(
                      title: Text(
                        p.l('已删除会话的结果', 'Result from a deleted session'),
                      ),
                      subtitle: Text(
                        save
                            ? p.l(
                                '仅重试保存，不会重新生成',
                                'Retry local save without generating again',
                              )
                            : p.l(
                                '仅重试下载，不会重新生成',
                                'Retry download without generating again',
                              ),
                      ),
                      onTap: () => p.guard(
                        () => save
                            ? p.c.retrySave(row['id'])
                            : p.c.retryDownload(row['id']),
                      ),
                    );
                  }
                  final row = rows[i], id = row['id'] as String;
                  final date = DateTime.fromMillisecondsSinceEpoch(
                    row['updatedAt'],
                  );
                  final loc = MaterialLocalizations.of(ctx);
                  return ListTile(
                    title: Text(
                      row['title'],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${loc.formatMediumDate(date)} · ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(date))}${p.c.store.get('drafts', id) != null ? p.l(' · 草稿', ' · Draft') : ''}',
                    ),
                    onTap: () async {
                      await p.c.openSession(id);
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        p._toEditor();
                      }
                    },
                    trailing: PopupMenuButton<String>(
                      tooltip: p.l('会话操作', 'Session actions'),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'rename',
                          child: Text(p.l('重命名', 'Rename')),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(p.l('删除', 'Delete')),
                        ),
                      ],
                      onSelected: (action) => p.guard(() async {
                        if (action == 'rename') {
                          final name = await _rename(ctx, row['title']);
                          if (name != null) await p.c.rename(id, name);
                        } else if (await p.ask(
                          p.l('删除这个会话？', 'Delete this session?'),
                          p.l(
                            '作品库中的图片不会删除。排队项将停止；已发送的请求可能继续并计费，迟到的结果仍会入库。',
                            'Library images are kept. Queued items stop; sent requests may still run and be billed. Late results will still be saved.',
                          ),
                          p.l('删除会话', 'Delete session'),
                        )) {
                          await p.c.deleteSession(id);
                        }
                      }),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    ),
  );
}

Future<String?> _rename(BuildContext context, String current) {
  var name = current;
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(tr(ctx, '重命名会话', 'Rename session')),
      content: TextFormField(
        initialValue: current,
        autofocus: true,
        maxLength: 60,
        onChanged: (v) => name = v,
        decoration: InputDecoration(labelText: tr(ctx, '标题', 'Title')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr(ctx, '取消', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, name),
          child: Text(tr(ctx, '保存', 'Save')),
        ),
      ],
    ),
  );
}

Future<void> _discard(_StudioPageState p) async {
  if (await p.ask(
    p.l('丢弃未发送的草稿？', 'Discard the unsent draft?'),
    p.l(
      '仅清除这份草稿的文字和参考图。',
      'Only this draft’s text and references will be cleared.',
    ),
    p.l('丢弃', 'Discard'),
  )) {
    await p.guard(p.c.discardDraft);
  }
}
