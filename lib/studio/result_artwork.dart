part of 'page.dart';

double _artAspect(StudioRow image) {
  final w = image['width'], h = image['height'];
  return w is num && h is num && w > 0 && h > 0 ? w / h : 1;
}

// Both single replies and carousel cards fit the original inside the same box.
Size _resultDisplaySize(StudioRow image, double viewportWidth) {
  final aspect = _artAspect(image);
  final height = (viewportWidth.clamp(0.0, 476.0) / aspect).clamp(0.0, 360.0);
  return Size(height * aspect, height);
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.page,
    required this.batch,
    required this.image,
    required this.ids,
    required this.viewportWidth,
    this.selected,
    this.onSelect,
  });
  final _StudioPageState page;
  final StudioRow batch, image;
  final List<String> ids;
  final double viewportWidth;
  final bool? selected;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final size = _resultDisplaySize(image, viewportWidth);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ResultImage(
          page: page,
          image: image,
          ids: ids,
          width: size.width,
          height: size.height,
          selected: selected,
          onSelect: onSelect,
        ),
        const SizedBox(height: 4),
        _ResultFooter(page: page, batch: batch, image: image),
      ],
    );
  }
}

class _ResultImage extends StatelessWidget {
  const _ResultImage({
    required this.page,
    required this.image,
    required this.ids,
    required this.width,
    required this.height,
    this.selected,
    this.onSelect,
  });
  final _StudioPageState page;
  final StudioRow image;
  final List<String> ids;
  final double width, height;
  final bool? selected;
  final VoidCallback? onSelect;
  @override
  Widget build(BuildContext context) {
    final id = image['id'] as String, index = ids.indexOf(id);
    final colors = Theme.of(context).colorScheme;
    final label = selected == false
        ? page.l('选择第 ${index + 1} 张图片', 'Select image ${index + 1}')
        : page.l('打开第 ${index + 1} 张原图', 'Open full image ${index + 1}');
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        borderRadius: BorderRadius.circular(14),
        color: colors.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('result-image-$id'),
          onTap: selected == false
              ? onSelect
              : () => page.guard(
                  () => showArtwork(context, page.c.library, ids, index),
                ),
          child: Stack(
            children: [
              _thumb(
                page,
                image,
                label,
                width: width,
                height: height,
                fit: BoxFit.contain,
              ),
              if (selected == true)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: colors.tertiary, width: 2.5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLowest,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.check_circle,
                              size: 19,
                              color: colors.tertiary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultFooter extends StatefulWidget {
  const _ResultFooter({
    required this.page,
    required this.batch,
    required this.image,
  });
  final _StudioPageState page;
  final StudioRow batch, image;
  @override
  State<_ResultFooter> createState() => _ResultFooterState();
}

class _ResultFooterState extends State<_ResultFooter> {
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

  @override
  Widget build(BuildContext context) {
    final page = widget.page, c = page.c, image = widget.image;
    final id = image['id'] as String;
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

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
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

    final meta = Text(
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
    );
    return SizedBox(
      width: double.infinity,
      key: ValueKey('result-footer-$id'),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [meta, actions],
      ),
    );
  }
}
