part of 'page.dart';

String? _artRatioLabel(int width, int height) {
  final scale = width.gcd(height);
  final x = width ~/ scale, y = height ~/ scale;
  // Irregular ratios are clearer as pixel dimensions alone.
  return x <= 24 && y <= 24 ? '$x:$y' : null;
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    super.key,
    required this.page,
    required this.batch,
    required this.image,
    required this.ids,
    required this.viewportWidth,
  });
  final _StudioPageState page;
  final StudioRow batch, image;
  final List<String> ids;
  final double viewportWidth;

  @override
  Widget build(BuildContext context) {
    final (imageSize: size, :cardSize, :actionsBeside) = _replyImageLayout(
      viewportWidth,
      _artAspect(image) ?? _requestedReplyImage(batch).aspect,
      MediaQuery.sizeOf(context).height,
    );
    final id = image['id'] as String, index = ids.indexOf(id);
    final label = page.l(
      '打开第 ${index + 1} 张原图',
      'Open full image ${index + 1}',
    );
    final theme = Theme.of(context);
    final width = image['width'], height = image['height'];
    final caption = width is int && height is int && width > 0 && height > 0
        ? [?_artRatioLabel(width, height), '$width × $height px'].join(' · ')
        : null;
    final picture = Semantics(
      button: true,
      child: InkWell(
        key: ValueKey('result-image-$id'),
        onTap: () =>
            page.guard(() => showArtwork(context, page.c.library, ids, index)),
        child: Stack(
          children: [
            _thumb(
              page,
              image,
              label,
              width: size.width,
              height: size.height,
              fit: BoxFit.contain,
            ),
            if (caption != null && size.width > 50 && size.height > 28)
              Positioned(
                left: 6,
                right: 6,
                bottom: 6,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xc4211d17),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        child: Text(
                          caption,
                          key: ValueKey('result-meta-$id'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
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
    );
    final actions = _ResultActions(
      page: page,
      batch: batch,
      image: image,
      vertical: actionsBeside,
    );
    return SizedBox.fromSize(
      size: cardSize,
      child: Material(
        color: Colors.transparent,
        borderRadius: _replyCorners,
        clipBehavior: Clip.antiAlias,
        child: actionsBeside
            ? Row(
                children: [
                  picture,
                  SizedBox(
                    width: _replyActionRailWidth,
                    height: size.height,
                    child: actions,
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: picture),
                  actions,
                ],
              ),
      ),
    );
  }
}

class _ResultActions extends StatefulWidget {
  const _ResultActions({
    required this.page,
    required this.batch,
    required this.image,
    required this.vertical,
  });
  final _StudioPageState page;
  final StudioRow batch, image;
  final bool vertical;
  @override
  State<_ResultActions> createState() => _ResultActionsState();
}

class _ResultActionsState extends State<_ResultActions> {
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
      style: IconButton.styleFrom(
        fixedSize: const Size.square(_replyActionExtent),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
    );

    final buttons = [
      button(
        'favorite',
        favorite ? page.l('取消收藏', 'Remove favorite') : page.l('收藏', 'Favorite'),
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
        c.hasRecovery || widget.page.submitting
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
              SnackBar(content: Text(page.l('已复制完整提示词', 'Full prompt copied'))),
            );
          }
        },
      ),
    ];
    final vertical = widget.vertical;
    return DecoratedBox(
      key: ValueKey('result-actions-$id'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: vertical
            ? null
            : Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _replyActionInset),
        child: vertical
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: buttons,
                ),
              )
            : Wrap(
                alignment: WrapAlignment.center,
                spacing: _replyActionSpacing,
                children: buttons,
              ),
      ),
    );
  }
}
