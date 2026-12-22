part of 'page.dart';

const double _referenceEdge = 80;

Widget _referenceStrip(_StudioPageState p, {required bool editable}) {
  final refs = p.c.references;
  final colors = Theme.of(p.context).colorScheme;
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
    side: BorderSide(color: colors.outlineVariant),
  );
  Widget tile(Widget child) => SizedBox.square(
    dimension: _referenceEdge,
    child: Material(
      color: colors.surfaceContainer,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
  final reorder = editable && refs.length > 1;
  Widget reference(int i) => tile(
    Stack(
      fit: StackFit.expand,
      children: [
        if (refs[i]['galleryId'] != null)
          Align(
            alignment: Alignment.bottomLeft,
            child: p.c.preparing(refs[i]['id'])
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: p.l('准备参考图', 'Loading reference'),
                      ),
                    ),
                  )
                : TextButton(
                    onPressed: editable
                        ? () => p.guard(() => p.c.prepareGallery(refs[i]))
                        : null,
                    child: Text(p.l('重试', 'Retry')),
                  ),
          )
        else
          Tooltip(
            triggerMode: reorder ? TooltipTriggerMode.manual : null,
            message: p.l('预览参考图 ${i + 1}', 'Preview reference ${i + 1}'),
            child: InkWell(
              onTap: () => _previewReference(p, refs[i], i),
              child: refs[i]['path'] is String
                  ? _thumb(
                      p,
                      refs[i],
                      p.l('参考图 ${i + 1}', 'Reference ${i + 1}'),
                      width: _referenceEdge,
                      height: _referenceEdge,
                      fit: BoxFit.cover,
                    )
                  : Icon(
                      Icons.broken_image_outlined,
                      semanticLabel: p.l('图片不可用', 'Image unavailable'),
                    ),
            ),
          ),
        if (editable)
          Positioned(
            top: 0,
            right: 0,
            // A round hit region leaves the center of the thumbnail tappable.
            child: ClipOval(
              child: SizedBox.square(
                dimension: 44,
                child: IconButton(
                  tooltip: p.l('移除参考图 ${i + 1}', 'Remove reference ${i + 1}'),
                  onPressed: p.picking
                      ? null
                      : () => p.guard(() => p.c.removeRef(i)),
                  padding: EdgeInsets.zero,
                  icon: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.surface,
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: SizedBox.square(
                      dimension: 26,
                      child: Icon(
                        Icons.close,
                        size: 16,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
  final add = tile(
    Tooltip(
      message: p.l('追加参考图', 'Add another reference'),
      child: InkWell(
        onTap: p.picking ? null : p.pick,
        child: Icon(
          Icons.add_photo_alternate_outlined,
          color: colors.onSurfaceVariant,
        ),
      ),
    ),
  );
  const padding = EdgeInsets.only(top: 2, bottom: 6);
  if (!reorder) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      primary: false,
      padding: padding,
      child: Row(
        spacing: 8,
        children: [
          for (var i = 0; i < refs.length; i++) reference(i),
          if (editable && refs.length < 4) add,
        ],
      ),
    );
  }
  // Matching files may be added twice. Keep each occurrence independently draggable.
  final seen = <Object?, int>{};
  final keys = [
    for (final ref in refs) ref['gallerySlot'] ?? ref['id'] ?? ref['path'],
  ];
  return SizedBox(
    height: _referenceEdge + padding.vertical,
    child: ReorderableListView(
      key: ValueKey(p.c.activeId),
      scrollDirection: Axis.horizontal,
      primary: false,
      padding: padding,
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) => p.guard(() => p.c.moveRef(from, to)),
      proxyDecorator: (child, index, animation) => ScaleTransition(
        scale: Tween(begin: 1.0, end: 1.05).animate(animation),
        child: child,
      ),
      footer: refs.length < 4 ? add : null,
      children: [
        for (final (i, id) in keys.indexed)
          ReorderableDelayedDragStartListener(
            key: ValueKey((
              id,
              seen.update(id, (n) => n + 1, ifAbsent: () => 0),
            )),
            index: i,
            child: Padding(
              padding: EdgeInsets.only(right: i == 3 ? 0 : 8),
              child: reference(i),
            ),
          ),
      ],
    ),
  );
}

Future<void> _previewReference(_StudioPageState p, StudioRow ref, int index) {
  p.focus.unfocus();
  final library = p.c.library;
  return Navigator.of(p.context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (context) {
        final title = tr(context, '参考图 ${index + 1}', 'Reference ${index + 1}');
        return Scaffold(
          appBar: AppBar(leading: const BackButton(), title: Text(title)),
          body: SafeArea(
            child: _referenceOriginal(context, library, ref, title),
          ),
        );
      },
    ),
  );
}

Widget _referenceOriginal(
  BuildContext context,
  MediaLibrary library,
  StudioRow ref,
  String title,
) {
  Widget unavailable() =>
      Center(child: Text(tr(context, '图片不可用', 'Image unavailable')));
  final path = ref['path'];
  if (path is! String ||
      !(path.startsWith('images/') || path.startsWith('references/'))) {
    return unavailable();
  }
  final File file;
  try {
    file = library.resolve(path);
  } on ArgumentError {
    return unavailable();
  } on FileSystemException {
    return unavailable();
  }
  final width = ref['width'], height = ref['height'];
  // Bound the long decode edge without enlarging small originals.
  final landscape = width is int && height is int && width >= height;
  final edge = landscape ? width : height;
  return InteractiveViewer(
    maxScale: 5,
    child: SizedBox.expand(
      child: Image.file(
        file,
        fit: BoxFit.contain,
        semanticLabel: title,
        cacheWidth: landscape && edge is int && edge > 3072 ? 3072 : null,
        cacheHeight: !landscape && edge is int && edge > 3072 ? 3072 : null,
        errorBuilder: (_, _, _) => unavailable(),
      ),
    ),
  );
}
