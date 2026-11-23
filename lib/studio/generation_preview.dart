part of 'page.dart';

class _GenerationPreview extends StatelessWidget {
  const _GenerationPreview({
    super.key,
    required this.batch,
    required this.state,
    required this.startedAt,
    required this.availableWidth,
    required this.batchMode,
  });

  final StudioRow batch;
  final String state;
  final int? startedAt;
  final double availableWidth;
  final bool batchMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final ratio = batch['ratio'];
    final pixels = RegExp(r'^(\d+)x(\d+)$').firstMatch('${batch['size']}');
    final sides =
        (pixels == null ? '$ratio'.split(':') : [pixels[1]!, pixels[2]!])
            .map(int.tryParse)
            .toList();
    final aspect =
        sides.length == 2 && (sides[0] ?? 0) > 0 && (sides[1] ?? 0) > 0
        ? sides[0]! / sides[1]!
        : 1.0;
    final caption = [
      if (ratio is String && ratio.isNotEmpty) ratio,
      if (pixels != null) '${pixels[1]} × ${pixels[2]}',
    ].join(' · ');
    final height = (availableWidth.clamp(0.0, 476.0) / aspect).clamp(
      0.0,
      batchMode ? 180.0 : 320.0,
    );
    final width = height * aspect;
    final stateLabel = switch (state) {
      'sending' => tr(context, '正在显影', 'Developing'),
      'saving' => tr(context, '正在保存', 'Saving'),
      'downloading' => tr(context, '正在下载', 'Downloading'),
      _ => tr(context, '排队中', 'Queued'),
    };
    final quiet = MediaQuery.disableAnimationsOf(context);
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: colors.outlineVariant),
        gradient: RadialGradient(
          radius: .95,
          colors: [colors.surfaceContainerLow, colors.surfaceContainerHighest],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _PaperGrain(colors.onSurface.withValues(alpha: .06)),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface.withValues(alpha: .92),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: colors.surfaceContainerLowest),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: width < 130 ? 7 : 13,
                    vertical: 8,
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 7,
                    runSpacing: 3,
                    children: [
                      ExcludeSemantics(
                        child: SizedBox.square(
                          dimension: 15,
                          child: state == 'queued'
                              ? Icon(
                                  Icons.schedule,
                                  size: 15,
                                  color: colors.onSurfaceVariant,
                                )
                              : quiet
                              ? Icon(
                                  Icons.timelapse,
                                  size: 15,
                                  color: colors.tertiary,
                                )
                              : CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.tertiary,
                                ),
                        ),
                      ),
                      Text(
                        stateLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                      if (state == 'sending' && startedAt != null)
                        _Elapsed(started: startedAt!),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (caption.isNotEmpty)
            Positioned(
              left: width < 130 ? 6 : 14,
              right: 5,
              bottom: 9,
              child: Text(
                caption,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  letterSpacing: .5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PaperGrain extends CustomPainter {
  const _PaperGrain(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (double y = 3; y < size.height; y += 5) {
      for (double x = 3; x < size.width; x += 5) {
        canvas.drawCircle(Offset(x, y), .45, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_PaperGrain old) => old.color != color;
}

class _Elapsed extends StatefulWidget {
  const _Elapsed({required this.started});
  final int started;
  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sec =
        ((DateTime.now().millisecondsSinceEpoch - widget.started) ~/ 1000)
            .clamp(0, 1 << 52);
    return Text(
      '${sec}s',
      semanticsLabel: tr(context, '已用 $sec 秒', '$sec seconds elapsed'),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
