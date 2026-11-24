part of 'page.dart';

class _BatchPager extends StatefulWidget {
  const _BatchPager({
    required this.page,
    required this.batch,
    required this.images,
    required this.width,
  });
  final _StudioPageState page;
  final StudioRow batch;
  final List<StudioRow> images;
  final double width;
  @override
  State<_BatchPager> createState() => _BatchPagerState();
}

class _BatchPagerState extends State<_BatchPager> {
  late String _shownId;
  @override
  void initState() {
    super.initState();
    _shownId = widget.images.first['id'] as String;
  }

  @override
  void didUpdateWidget(_BatchPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A sibling can finish late; don't replace the image the user is viewing.
    if (!widget.images.any((image) => image['id'] == _shownId)) {
      final previous = oldWidget.images.indexWhere(
        (image) => image['id'] == _shownId,
      );
      _shownId =
          widget.images[previous.clamp(0, widget.images.length - 1)]['id']
              as String;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ids = [for (final image in widget.images) image['id'] as String];
    final index = ids.indexOf(_shownId), batchId = widget.batch['id'];
    void show(int i) => setState(() => _shownId = ids[i]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ids.length > 1)
          Row(
            children: [
              Expanded(
                child: Text(
                  '${index + 1} / ${ids.length}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              IconButton(
                key: ValueKey('batch-prev-$batchId'),
                tooltip: widget.page.l('上一张', 'Previous image'),
                onPressed: index > 0 ? () => show(index - 1) : null,
                icon: const Icon(Icons.chevron_left, size: 20),
              ),
              TextButton.icon(
                key: ValueKey('batch-next-$batchId'),
                iconAlignment: IconAlignment.end,
                onPressed: index + 1 < ids.length
                    ? () => show(index + 1)
                    : null,
                icon: const Icon(Icons.chevron_right, size: 20),
                label: Text(widget.page.l('下一张', 'Next')),
              ),
            ],
          ),
        _ResultCard(
          page: widget.page,
          batch: widget.batch,
          image: widget.images[index],
          ids: ids,
          viewportWidth: widget.width,
        ),
      ],
    );
  }
}
