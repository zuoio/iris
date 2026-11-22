part of 'page.dart';

class _ResultArtwork extends StatefulWidget {
  const _ResultArtwork({
    super.key,
    required this.page,
    required this.batch,
    required this.image,
    required this.ids,
    required this.viewportWidth,
    required this.batchMode,
  });

  final _StudioPageState page;
  final StudioRow batch, image;
  final List<String> ids;
  final double viewportWidth;
  final bool batchMode;

  @override
  State<_ResultArtwork> createState() => _ResultArtworkState();
}

class _ResultArtworkState extends State<_ResultArtwork> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.page.guard(action);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  double _aspect(StudioRow row) {
    final w = row['width'], h = row['height'];
    return w is num && h is num && w > 0 && h > 0 ? w / h : 1;
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page, c = page.c, image = widget.image;
    final id = image['id'] as String, index = widget.ids.indexOf(id);
    final theme = Theme.of(context), colors = theme.colorScheme;
    final favorite = image['favorite'] == true;
    final prompt = (widget.batch['prompt'] ?? image['prompt']) as String? ?? '';
    final ratio = widget.batch['ratio'] ?? image['ratio'];
    final quality = _quality(
      context,
      widget.batch['quality'] ?? image['quality'] ?? 'auto',
    );

    Widget button(
      String name,
      String label,
      IconData icon,
      Future<void> Function()? action, {
      Color? color,
    }) => IconButton(
      key: ValueKey('result-$name-$id'),
      tooltip: label,
      onPressed: _busy || action == null ? null : () => _run(action),
      icon: Icon(icon, size: 19),
      color: color ?? colors.onSurfaceVariant,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
    );

    final actions = Wrap(
      children: [
        button(
          'favorite',
          favorite
              ? page.l('取消收藏', 'Remove favorite')
              : page.l('收藏', 'Favorite'),
          favorite ? Icons.star_rounded : Icons.star_border_rounded,
          () => c.library.favorite(id, !favorite),
          color: favorite ? colors.tertiary : null,
        ),
        button(
          'save',
          page.l('保存原图到相册', 'Save original to gallery'),
          Icons.save_alt_outlined,
          () async {
            final saved = await c.library.saveToGallery(id);
            if (saved && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    page.l('原图已保存到相册。', 'Original saved to gallery.'),
                  ),
                ),
              );
            }
          },
        ),
        button(
          'reference',
          page.l('用作参考图', 'Use as reference'),
          Icons.add_photo_alternate_outlined,
          c.busy(c.activeId) || c.hasRecovery
              ? null
              : () async {
                  final session = c.activeId;
                  final ref = await c.library.artworkReference(id);
                  // useReference takes ownership of the pin only after the handoff.
                  if (!mounted || c.activeId != session) {
                    c.library.releaseReference(ref['path']);
                    throw const StudioError('draftChanged');
                  }
                  await c.useReference(ref);
                  if (mounted) page._toEditor();
                },
        ),
        button(
          'copy',
          page.l('复制完整提示词', 'Copy full prompt'),
          Icons.copy_outlined,
          () async {
            await Clipboard.setData(ClipboardData(text: prompt));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(page.l('已复制完整提示词', 'Full prompt copied')),
                ),
              );
            }
          },
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = widget.viewportWidth
            .clamp(0.0, constraints.maxWidth)
            .toDouble();
        if (available == 0) return const SizedBox.shrink();
        final aspect = _aspect(image);
        var widest = aspect;
        if (widget.batchMode) {
          // Fit even the widest sibling so all results keep the same height.
          for (final siblingId in widget.ids) {
            final sibling = c.store.get('images', siblingId);
            if (sibling == null) continue;
            final siblingAspect = _aspect(sibling);
            if (siblingAspect > widest) widest = siblingAspect;
          }
        }
        final maxWidth = widget.batchMode
            ? available
            : available.clamp(0.0, 476.0).toDouble();
        final height = (maxWidth / widest)
            .clamp(0.0, widget.batchMode ? 180.0 : 360.0)
            .toDouble();
        final width = (height * aspect).clamp(0.0, available).toDouble();
        // Reserve two touch targets for very narrow portraits, not a wider crop.
        final tileWidth = widget.batchMode
            ? width.clamp(88.0.clamp(0.0, available), available).toDouble()
            : available;
        final label = page.l(
          '打开第 ${index + 1} 张原图',
          'Open full image ${index + 1}',
        );
        return SizedBox(
          width: tileWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Material(
                borderRadius: BorderRadius.circular(14),
                color: colors.surfaceContainerLow,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('result-image-$id'),
                  onTap: _busy || index < 0
                      ? null
                      : () => _run(
                          () => showArtwork(
                            context,
                            c.library,
                            widget.ids,
                            index,
                          ),
                        ),
                  child: _thumb(
                    page,
                    image,
                    label,
                    width: width,
                    height: height,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: tileWidth,
                key: ValueKey('result-footer-$id'),
                child: Wrap(
                  spacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      [
                        ?ratio,
                        if (image['width'] != null && image['height'] != null)
                          "${image['width']} × ${image['height']} px",
                        quality,
                      ].join(' · '),
                      key: ValueKey('result-meta-$id'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    actions,
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
