part of 'page.dart';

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
  @override
  State<_BatchCarousel> createState() => _BatchCarouselState();
}

class _BatchCarouselState extends State<_BatchCarousel> {
  late PageController _pages;
  String? _pickedId;
  int get _index => widget.images
      .indexWhere((r) => r['id'] == _pickedId)
      .clamp(0, widget.images.length - 1);
  // Pages share a snapping interval; the image inside each page retains its actual aspect.
  double get _widest =>
      widget.images.map(_artAspect).reduce((a, b) => a > b ? a : b);
  double get _height =>
      ((widget.width * .88 - 10).clamp(1.0, double.infinity) / _widest).clamp(
        0.0,
        180.0,
      );
  double get _fraction => widget.width <= 0
      ? 1
      : ((_height * _widest + 10) / widget.width).clamp(.01, 1.0);
  PageController _controller() => PageController(
    initialPage: _index,
    keepPage: false,
    viewportFraction: _fraction,
  );
  @override
  void initState() {
    super.initState();
    _pages = _controller();
  }

  @override
  void didUpdateWidget(_BatchCarousel old) {
    super.didUpdateWidget(old);
    final oldIndex = old.images
        .indexWhere((r) => r['id'] == _pickedId)
        .clamp(0, old.images.length - 1);
    if (_pickedId != null && !widget.images.any((r) => r['id'] == _pickedId)) {
      _pickedId = null;
    }
    // Earlier requests can finish later. Preserve the chosen image, not its old slot.
    if (_fraction != _pages.viewportFraction || oldIndex != _index) {
      final previous = _pages;
      _pages = _controller();
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images,
        ids = [for (final image in images) image['id'] as String];
    final index = _index;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: _height,
          child: KeyedSubtree(
            key: ObjectKey(_pages),
            child: PageView.builder(
              key: ValueKey('batch-carousel-${widget.batch['id']}'),
              controller: _pages,
              allowImplicitScrolling: true,
              itemCount: images.length,
              onPageChanged: (i) => setState(() => _pickedId = ids[i]),
              itemBuilder: (context, i) => Center(
                child: _ResultImage(
                  page: widget.page,
                  image: images[i],
                  ids: ids,
                  width: _height * _artAspect(images[i]),
                  height: _height,
                  selected: i == index,
                  onSelect: () => MediaQuery.disableAnimationsOf(context)
                      ? _pages.jumpToPage(i)
                      : _pages.animateToPage(
                          i,
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                        ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _ResultFooter(
          page: widget.page,
          batch: widget.batch,
          image: images[index],
          position: '${index + 1} / ${images.length}',
        ),
      ],
    );
  }
}
