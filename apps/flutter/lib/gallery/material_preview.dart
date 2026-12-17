part of 'gallery_page.dart';

Widget _thumbnail(BuildContext ctx, GalleryRepository repo, GalleryItem item) {
  Widget missing(BuildContext ctx, Object error, StackTrace? stack) => Center(
    child: Icon(
      Icons.broken_image_outlined,
      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
      semanticLabel: tr(ctx, '图片不可用', 'Image unavailable'),
    ),
  );
  if (item.local) {
    return FutureBuilder<File>(
      future: repo.media.thumbnail(item.data['reference']['path']),
      builder: (ctx, snap) => snap.hasError
          ? missing(ctx, snap.error!, null)
          : snap.hasData
          ? Image.file(snap.data!, fit: BoxFit.cover, errorBuilder: missing)
          : const SizedBox.shrink(),
    );
  }
  return Image.network(
    item.data['thumbnailUrl'],
    fit: BoxFit.cover,
    cacheWidth: 384,
    errorBuilder: missing,
  );
}

class _Preview extends StatefulWidget {
  const _Preview({
    required this.repo,
    required this.variants,
    required this.initial,
    required this.selected,
  });
  final GalleryRepository repo;
  final List<GalleryItem> variants;
  final GalleryItem initial;
  final GalleryItem? selected;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late GalleryItem item = widget.initial;
  late Future<RecordMap?> original;
  String t(String zh, String en) => tr(context, zh, en);
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    final repo = widget.repo;
    original = item.local
        ? Future.value(item.data['reference'] as RecordMap)
        : repo.acquire(item.id).then<RecordMap?>((ref) {
            repo.media.releaseReference(ref['path']);
            return ref;
          }, onError: (Object _) => null);
  }

  void change(GalleryItem next) => setState(() {
    item = next;
    load();
  });
  @override
  Widget build(BuildContext context) {
    final active = widget.selected?.id == item.id;
    final variants = widget.variants;
    final modes = variants.map((v) => v.depth).toSet();
    final views = variants.where((v) => v.depth == item.depth);
    final theme = Theme.of(context), cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(item.title)),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: FutureBuilder<RecordMap?>(
                key: ValueKey(item.id),
                future: original,
                builder: (ctx, snap) {
                  if (snap.connectionState == ConnectionState.done &&
                      !snap.hasData) {
                    return Center(
                      child: TextButton.icon(
                        onPressed: () => setState(load),
                        icon: const Icon(Icons.refresh),
                        label: Text(
                          t('无法读取原图，点击重试', 'Could not load original. Retry'),
                        ),
                      ),
                    );
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return OriginalPreview(
                    library: widget.repo.media,
                    row: snap.data!,
                  );
                },
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .42,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    if (modes.length > 1)
                      Row(
                        spacing: 8,
                        children: [
                          for (final depth in [false, true])
                            ChoiceChip(
                              label: Text(
                                depth ? t('深度', 'Depth') : t('白模', 'Model'),
                              ),
                              selected: item.depth == depth,
                              onSelected: (_) => change(
                                variants
                                        .where(
                                          (v) =>
                                              v.view == item.view &&
                                              v.depth == depth,
                                        )
                                        .firstOrNull ??
                                    variants.firstWhere(
                                      (v) => v.depth == depth,
                                    ),
                              ),
                            ),
                        ],
                      ),
                    if (views.length > 1)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 8,
                          children: [
                            for (final v in views)
                              ChoiceChip(
                                showCheckmark: false,
                                selected: item.id == v.id,
                                avatar: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: SizedBox.square(
                                    dimension: 32,
                                    child: _thumbnail(context, widget.repo, v),
                                  ),
                                ),
                                label: Text(v.view),
                                onSelected: (_) => change(v),
                              ),
                          ],
                        ),
                      ),
                    if (item.description.isNotEmpty)
                      Text(
                        item.description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context, item),
                      icon: Icon(active ? Icons.remove : Icons.add),
                      label: Text(
                        active ? t('取消选择', 'Deselect') : t('选择素材', 'Select'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
