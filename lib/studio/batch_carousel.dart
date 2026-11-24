part of 'page.dart';

// Fling speed must not turn a short drag into a page change. The release
// position selects the nearest card; a spring completes the remaining travel.
class _CardSnapPhysics extends ScrollPhysics {
  const _CardSnapPhysics(this.stride, {super.parent});
  final double stride;
  @override
  _CardSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _CardSnapPhysics(stride, parent: buildParent(ancestor));
  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange || stride <= 0) {
      return super.createBallisticSimulation(position, velocity);
    }
    final target = ((position.pixels / stride).round() * stride).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final tolerance = toleranceFor(position);
    if ((target - position.pixels).abs() <= tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      0,
      tolerance: tolerance,
    );
  }
}

class _BatchCarousel extends StatefulWidget {
  const _BatchCarousel({
    required this.page,
    required this.batch,
    required this.images,
    required this.width,
  });
  final _StudioPageState page;
  final StudioRow batch;
  final List<StudioRow> images;
  final double width;
  // Keep a usable footer under portraits, without making the image itself wider.
  double get cardWidth => images
      .fold(208.0, (double w, image) {
        final width = _resultDisplaySize(image, this.width).width;
        return width > w ? width : w;
      })
      .clamp(0.0, width);
  static const gap = 12.0;
  double get stride => cardWidth + gap;
  @override
  State<_BatchCarousel> createState() => _BatchCarouselState();
}

class _BatchCarouselState extends State<_BatchCarousel> {
  late ScrollController _scroll;
  String? _pickedId;
  int _indexOf(_BatchCarousel w) => w.images
      .indexWhere((r) => r['id'] == _pickedId)
      .clamp(0, w.images.length - 1);
  ScrollController _controller() => ScrollController(
    initialScrollOffset: _indexOf(widget) * widget.stride,
    keepScrollOffset: false,
  )..addListener(_track);
  void _track() {
    if (!_scroll.hasClients) return;
    final i = (_scroll.offset / widget.stride).round().clamp(
      0,
      widget.images.length - 1,
    );
    if (i != _indexOf(widget)) {
      setState(() => _pickedId = widget.images[i]['id'] as String);
    }
  }

  void _go(int index) {
    if (!_scroll.hasClients) return;
    final target = index * widget.stride;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll = _controller();
  }

  @override
  void didUpdateWidget(_BatchCarousel old) {
    super.didUpdateWidget(old);
    final oldIndex = _indexOf(old);
    if (!widget.images.any((r) => r['id'] == _pickedId)) _pickedId = null;
    // Re-anchor after a rotation or a late result inserted before the chosen image.
    if (old.stride != widget.stride || oldIndex != _indexOf(widget)) {
      final previous = _scroll..removeListener(_track);
      _scroll = _controller();
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget, images = w.images;
    final ids = [for (final image in images) image['id'] as String];
    final index = _indexOf(w), batchId = w.batch['id'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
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
                tooltip: w.page.l('上一张', 'Previous image'),
                onPressed: index > 0 ? () => _go(index - 1) : null,
                icon: const Icon(Icons.chevron_left, size: 20),
              ),
              TextButton.icon(
                key: ValueKey('batch-next-$batchId'),
                iconAlignment: IconAlignment.end,
                onPressed: index + 1 < ids.length ? () => _go(index + 1) : null,
                icon: const Icon(Icons.chevron_right, size: 20),
                label: Text(w.page.l('下一张', 'Next')),
              ),
            ],
          ),
        KeyedSubtree(
          key: ObjectKey(_scroll),
          child: SingleChildScrollView(
            key: ValueKey('batch-carousel-$batchId'),
            scrollDirection: Axis.horizontal,
            controller: _scroll,
            physics: _CardSnapPhysics(
              w.stride,
              parent: const ClampingScrollPhysics(),
            ),
            padding: EdgeInsets.only(right: w.width - w.cardWidth),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: _BatchCarousel.gap,
              children: [
                for (var i = 0; i < images.length; i++)
                  SizedBox(
                    key: ValueKey(ids[i]),
                    width: w.cardWidth,
                    child: _ResultCard(
                      page: w.page,
                      batch: w.batch,
                      image: images[i],
                      ids: ids,
                      viewportWidth: w.width,
                      selected: i == index,
                      onSelect: () => _go(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
