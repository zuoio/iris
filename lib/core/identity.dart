import 'package:material_ui/material_ui.dart';

class IrisMark extends StatelessWidget {
  const IrisMark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: const _MarkPainter()),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 40);
    final p = Paint()..color = const Color(0xff191815);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 40, 40),
        const Radius.circular(12),
      ),
      p,
    );
    p
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..color = const Color(0xfff8f4eb);
    c.drawCircle(const Offset(20, 20), 9.2, p);
    p
      ..style = PaintingStyle.fill
      ..color = const Color(0xffe8562d);
    c.drawCircle(const Offset(24.4, 14.9), 5.1, p);
    p.color = const Color(0xfff8f4eb);
    c.drawCircle(const Offset(20, 20), 2.25, p);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}

class IrisEyebrow extends StatelessWidget {
  const IrisEyebrow(this.text, {super.key, this.pill = false});
  final String text;
  final bool pill;
  @override
  Widget build(BuildContext ctx) {
    final cs = Theme.of(ctx).colorScheme;
    final label = Text(
      text,
      style: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 10,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.65,
        color: cs.onSurfaceVariant,
      ),
    );
    if (!pill) return label;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: const Color(0xffe4542b),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: cs.tertiary.withValues(alpha: .12),
                    spreadRadius: 3,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 9),
            label,
          ],
        ),
      ),
    );
  }
}

class IrisHeading extends StatelessWidget {
  const IrisHeading({
    super.key,
    required this.kicker,
    required this.title,
    this.detail,
    this.action,
    this.leading,
  });
  final String kicker, title;
  final String? detail;
  final Widget? action, leading;
  @override
  Widget build(BuildContext ctx) {
    final cs = Theme.of(ctx).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (leading == null)
          IrisEyebrow(kicker)
        else
          Row(
            children: [
              leading!,
              const SizedBox(width: 8),
              Flexible(child: IrisEyebrow(kicker)),
            ],
          ),
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1.3,
                  fontSize: 34,
                  height: 1.15,
                  color: cs.onSurface,
                ),
              ),
            ),
            ?action,
          ],
        ),
        if (detail != null) ...[
          const SizedBox(height: 5),
          Text(
            detail!,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class PaperPanel extends StatelessWidget {
  const PaperPanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.raised = false,
  });
  final Widget child;
  final EdgeInsets padding;
  final bool raised;
  @override
  Widget build(BuildContext ctx) {
    final c = Theme.of(ctx).colorScheme;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: raised ? c.surfaceContainerLowest : c.surfaceContainerLow,
        borderRadius: BorderRadius.circular(raised ? 20 : 15),
        border: Border.all(color: c.outlineVariant),
        boxShadow: raised
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .055),
                  blurRadius: 18,
                  offset: const Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(raised ? 20 : 15),
        child: child,
      ),
    );
  }
}
