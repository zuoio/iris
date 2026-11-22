part of 'page.dart';

class _Batch extends StatelessWidget {
  const _Batch({super.key, required this.page, required this.batch});
  final _StudioPageState page;
  final StudioRow batch;
  @override
  Widget build(BuildContext context) {
    final c = page.c, rows = c.items(batch['id']);
    final ids = [
      for (final row in rows)
        if (c.status(row) == 'success' &&
            c.store.get('images', row['id']) != null)
          row['id'] as String,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PromptTurn(page: page, batch: batch),
          const SizedBox(height: 16),
          _ReplyHeader(page: page, batch: batch),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (ctx, box) {
              Widget result(StudioRow row) {
                final state = c.visibleStatus(row), id = row['id'] as String;
                final image = c.store.get('images', id);
                if (state == 'success' && image != null) {
                  return _ResultArtwork(
                    key: ValueKey('artwork-$id'),
                    page: page,
                    batch: batch,
                    image: image,
                    ids: ids,
                    viewportWidth: box.maxWidth,
                    batchMode: rows.length > 1,
                  );
                }
                return _statusTile(ctx, page, row, state, box.maxWidth);
              }

              if (rows.length == 1) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: result(rows.single),
                );
              }
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [for (final row in rows) result(row)],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _statusTile(
    BuildContext context,
    _StudioPageState p,
    StudioRow row,
    String state,
    double availableWidth,
  ) {
    final c = p.c, id = row['id'] as String;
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
      width: availableWidth.clamp(0.0, 250.0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '#${(row['index'] as int) + 1} · $label',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (batch['size'] is String)
            Text(
              '${batch['ratio']} · ${batch['size'].toString().replaceAll('x', ' × ')} px',
              style: Theme.of(context).textTheme.bodySmall,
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
    p.l('重置输入？', 'Reset input?'),
    p.l(
      '仅清除这份草稿的文字和参考图。',
      'Only this draft’s text and references will be cleared.',
    ),
    p.l('重置', 'Reset'),
  )) {
    await p.guard(p.c.discardDraft);
  }
}
