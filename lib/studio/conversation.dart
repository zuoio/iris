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
                  final aspect = _artAspect(image);
                  final height = (box.maxWidth.clamp(0.0, 476.0) / aspect)
                      .clamp(0.0, 360.0);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ResultImage(
                        page: page,
                        image: image,
                        ids: ids,
                        width: height * aspect,
                        height: height,
                      ),
                      const SizedBox(height: 4),
                      _ResultFooter(page: page, batch: batch, image: image),
                    ],
                  );
                }
                if (const {
                  'queued',
                  'sending',
                  'downloading',
                  'saving',
                }.contains(state)) {
                  return _GenerationPreview(
                    key: ValueKey('generation-preview-$id'),
                    batch: batch,
                    state: state,
                    startedAt: row['startedAt'] as int?,
                    availableWidth: box.maxWidth,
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
              final unfinished = rows.where((r) => !ids.contains(r['id']));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (ids.isNotEmpty)
                    _BatchCarousel(
                      page: page,
                      batch: batch,
                      images: [
                        for (final id in ids) c.store.get('images', id)!,
                      ],
                      width: box.maxWidth,
                    ),
                  if (ids.isNotEmpty && unfinished.isNotEmpty)
                    const SizedBox(height: 10),
                  if (unfinished.isNotEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [for (final row in unfinished) result(row)],
                      ),
                    ),
                ],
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
    final removed = state == 'success';
    final title = switch (state) {
      'success' => p.l('作品已移除', 'Artwork removed'),
      'notSent' => p.l('这张画面尚未发送', 'Request not sent'),
      'uncertain' => p.l('暂未确认生成结果', 'Generation not confirmed'),
      'resultLost' => p.l('未能取回这张画面', 'Image unavailable'),
      'saveFailed' => p.l('这张画面未能保存', 'Image could not be saved'),
      'downloadFailed' => p.l('这张画面未能下载', 'Image could not be downloaded'),
      _ => p.l('这张画面没有生成成功', 'This image could not be generated'),
    };
    final detail = removed
        ? p.l('这张作品已从作品库删除。', 'This image was removed from your library.')
        : row['error'] is String && (row['error'] as String).isNotEmpty
        ? _error(context, row['error'])
        : switch (state) {
            'uncertain' || 'resultLost' => p.l(
              '供应商可能已处理这次请求。',
              'The provider may have processed the request.',
            ),
            'saveFailed' || 'downloadFailed' => p.l(
              '重试此步骤不会重新生成图片。',
              'Retrying this step won’t generate another image.',
            ),
            'notSent' => p.l(
              '请求尚未发送给供应商。',
              'The request did not reach the provider.',
            ),
            _ => p.l('未收到可用的图片。', 'No usable image was returned.'),
          };
    final action = switch (state) {
      'failed' || 'uncertain' || 'resultLost' => p.l('重新生成', 'Regenerate'),
      'notSent' => p.l('发送此项', 'Send this item'),
      'saveFailed' => p.l('仅重试本地保存', 'Retry local save only'),
      'downloadFailed' => p.l('仅重试下载', 'Retry download only'),
      _ => null,
    };
    return _GenerationFailure(
      key: ValueKey('generation-status-$id'),
      width: availableWidth.clamp(0.0, 340.0),
      title: title,
      detail: detail,
      removed: removed,
      action: action,
      onRetry: () => p.guard(() async {
        if (state == 'saveFailed') return c.retrySave(id);
        if (state == 'downloadFailed') return c.retryDownload(id);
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
    );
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
        appBar: AppBar(title: Text(p.l('历史对话', 'Conversations'))),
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
                      maxLines: 1,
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
                          final name = await askSessionTitle(ctx, row['title']);
                          if (name != null) await p.c.rename(id, name);
                        } else if (await confirmSessionRemoval(
                              ctx,
                              row['title'],
                            ) ==
                            true) {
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
