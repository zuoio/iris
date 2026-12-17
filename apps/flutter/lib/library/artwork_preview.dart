part of 'library.dart';

Future<void> showArtwork(
  BuildContext context,
  MediaLibrary library,
  List<String> ids,
  int index, {
  UseReference? onUseReference,
}) async {
  if (ids.isEmpty) return;
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ArtworkPreview(
        library: library,
        ids: List.unmodifiable(ids),
        index: index.clamp(0, ids.length - 1),
        onUseReference: onUseReference ?? library.onUseReference,
      ),
    ),
  );
}

class _ArtworkPreview extends StatefulWidget {
  const _ArtworkPreview({
    required this.library,
    required this.ids,
    required this.index,
    this.onUseReference,
  });
  final MediaLibrary library;
  final List<String> ids;
  final int index;
  final UseReference? onUseReference;
  @override
  State<_ArtworkPreview> createState() => _ArtworkPreviewState();
}

enum _Action { reference, export, gallery, share, delete }

class _ArtworkPreviewState extends State<_ArtworkPreview> {
  late String current = widget.ids[widget.index];
  bool busy = false;
  Future<void> _act(_Action action, String id) async {
    if (busy) return;
    setState(() => busy = true);
    final library = widget.library;
    try {
      switch (action) {
        case _Action.reference:
          final ref = await library.artworkReference(id);
          await widget.onUseReference!(ref);
          if (mounted && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(context);
          }
        case _Action.delete:
          if (await _confirmDelete(context, library, {id}) &&
              mounted &&
              !widget.ids.any((v) => library.store.get('images', v) != null)) {
            Navigator.pop(context);
          }
        case _Action.gallery:
        case _Action.export:
          final gallery = action == _Action.gallery;
          final saved = await (gallery
              ? library.saveToGallery(id)
              : library.exportFile(id));
          if (saved && mounted) {
            _notice(
              context,
              gallery
                  ? tr(context, '原图已保存到相册。', 'Original saved to gallery.')
                  : tr(context, '原图已导出。', 'Original exported.'),
            );
          }
        case _Action.share:
          final box = context.findRenderObject() as RenderBox;
          await library.share(
            id,
            origin: box.localToGlobal(Offset.zero) & box.size,
          );
      }
    } catch (e) {
      if (mounted) {
        _notice(
          context,
          e is MediaException
              ? tr(context, e.zh, e.en)
              : action == _Action.reference
              ? tr(
                  context,
                  '未能添加参考图。请检查创作是否进行中或已满 4 张。',
                  'Reference not added. Check whether the studio is busy or already has four images.',
                )
              : tr(
                  context,
                  '操作未完成，请检查权限、文件和可用空间后重试。',
                  'Action not completed. Check permissions, the file and free space, then try again.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library.store,
    builder: (context, _) {
      final rows = widget.ids
          .where((id) => widget.library.store.get('images', id) != null)
          .toList();
      final i = rows.contains(current)
          ? rows.indexOf(current)
          : widget.index.clamp(0, math.max<int>(0, rows.length - 1)).toInt();
      final id = rows.isEmpty ? null : rows[i];
      final row = id == null ? null : widget.library.store.get('images', id);
      return Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: () => Navigator.pop(context)),
          title: Text(
            row == null
                ? tr(context, '作品已移除', 'Artwork removed')
                : '${i + 1} / ${rows.length}',
          ),
          actions: [
            if (row != null && id != null) ...[
              IconButton(
                tooltip: row['favorite'] == true
                    ? tr(context, '取消收藏', 'Remove favorite')
                    : tr(context, '收藏作品', 'Favorite artwork'),
                icon: Icon(
                  row['favorite'] == true
                      ? Icons.favorite
                      : Icons.favorite_border,
                ),
                onPressed: busy
                    ? null
                    : () => _guard(
                        context,
                        () => widget.library.favorite(
                          id,
                          row['favorite'] != true,
                        ),
                      ),
              ),
              PopupMenuButton<_Action>(
                enabled: !busy,
                tooltip: tr(context, '作品操作', 'Artwork actions'),
                onSelected: (v) => _act(v, id),
                itemBuilder: (ctx) => [
                  if (widget.onUseReference != null)
                    PopupMenuItem(
                      value: _Action.reference,
                      child: Text(tr(ctx, '用作参考图', 'Use as reference')),
                    ),
                  PopupMenuItem(
                    value: _Action.export,
                    child: Text(tr(ctx, '导出原文件', 'Export original file')),
                  ),
                  PopupMenuItem(
                    value: _Action.gallery,
                    child: Text(tr(ctx, '保存到相册', 'Save to gallery')),
                  ),
                  PopupMenuItem(
                    value: _Action.share,
                    child: Text(tr(ctx, '系统分享', 'Share original')),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: _Action.delete,
                    child: Text(tr(ctx, '删除作品', 'Delete artwork')),
                  ),
                ],
              ),
            ],
          ],
        ),
        body: row == null
            ? Center(
                child: Text(
                  tr(
                    context,
                    '此作品不再可用。',
                    'This artwork is no longer available.',
                  ),
                ),
              )
            : SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: OriginalPreview(
                        key: ValueKey(id),
                        library: widget.library,
                        row: row,
                      ),
                    ),
                    if (busy) const LinearProgressIndicator(),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            tooltip: tr(context, '上一张', 'Previous artwork'),
                            onPressed: busy || i == 0
                                ? null
                                : () => setState(() => current = rows[i - 1]),
                            icon: const Icon(Icons.arrow_back),
                          ),
                          Flexible(
                            child: TextButton.icon(
                              icon: const Icon(Icons.info_outline),
                              label: Text(
                                tr(context, '作品详情', 'Artwork details'),
                              ),
                              onPressed: () =>
                                  _details(context, widget.library, row),
                            ),
                          ),
                          IconButton(
                            tooltip: tr(context, '下一张', 'Next artwork'),
                            onPressed: busy || i == rows.length - 1
                                ? null
                                : () => setState(() => current = rows[i + 1]),
                            icon: const Icon(Icons.arrow_forward),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      );
    },
  );
}

class OriginalPreview extends StatelessWidget {
  const OriginalPreview({super.key, required this.library, required this.row});
  final MediaLibrary library;
  final MediaRecord row;
  @override
  Widget build(BuildContext context) {
    final w = row['width'] as int? ?? 1, h = row['height'] as int? ?? 1;
    final size = MediaQuery.sizeOf(context),
        dpr = MediaQuery.devicePixelRatioOf(context);
    final edge = math.min(
      3072,
      (math.max(size.width, size.height) * dpr * 1.5).ceil(),
    );
    final path = row['path'];
    if (path is! String) return _missing(context);
    return InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      child: SizedBox.expand(
        child: Image.file(
          library.resolve(path),
          fit: BoxFit.contain,
          cacheWidth: w >= h ? math.min(w, edge) : null,
          cacheHeight: w < h ? math.min(h, edge) : null,
          semanticLabel: tr(context, '原图预览', 'Original image preview'),
          errorBuilder: (context, _, _) => _missing(context),
        ),
      ),
    );
  }
}

Future<void> _details(
  BuildContext context,
  MediaLibrary library,
  MediaRecord row,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final refs = row['references'];
      final ms = row['createdAt'];
      final date = ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
      final l = MaterialLocalizations.of(ctx);
      String val(String k) {
        final s = row[k]?.toString();
        return s == null || s.isEmpty ? '—' : s;
      }

      final fields = [
        (tr(ctx, '供应商', 'Provider'), val('providerName')),
        (tr(ctx, '模型', 'Model'), val('model')),
        (
          tr(ctx, '实际像素', 'Actual pixels'),
          '${val('width')} × ${val('height')}',
        ),
        (tr(ctx, '比例', 'Aspect ratio'), val('ratio')),
        (tr(ctx, '质量', 'Quality'), val('quality')),
        (tr(ctx, '请求分辨率', 'Requested resolution'), val('resolution')),
        (
          tr(ctx, '创建时间', 'Created'),
          date == null
              ? '—'
              : '${l.formatFullDate(date)} · ${l.formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(ctx))}',
        ),
      ];
      return FractionallySizedBox(
        heightFactor: .85,
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(ctx, '作品详情', 'Artwork details'),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  CloseButton(onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const SizedBox(height: 12),
              Text(tr(ctx, '提示词', 'Prompt'), style: theme.textTheme.labelLarge),
              const SizedBox(height: 6),
              SelectableText(val('prompt'), style: theme.textTheme.bodyLarge),
              const Divider(height: 28),
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Wrap(
                    spacing: 16,
                    children: [
                      Text(
                        field.$1,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      SelectableText(field.$2),
                    ],
                  ),
                ),
              if (refs is List && refs.isNotEmpty) ...[
                const Divider(height: 28),
                Text(
                  tr(ctx, '参考图', 'References'),
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final ref in refs.whereType<Map<String, dynamic>>())
                      if (ref['path'] is String)
                        SizedBox.square(
                          dimension: 72,
                          child: Semantics(
                            button: true,
                            label: tr(ctx, '查看参考图', 'View reference'),
                            child: GestureDetector(
                              onTap: () => Navigator.of(ctx).push<void>(
                                MaterialPageRoute(
                                  builder: (c) => Scaffold(
                                    appBar: AppBar(
                                      title: Text(tr(c, '参考图', 'Reference')),
                                    ),
                                    body: SafeArea(
                                      child: OriginalPreview(
                                        library: library,
                                        row: ref,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              child: _Thumbnail(
                                library: library,
                                path: ref['path'],
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
