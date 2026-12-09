part of 'page.dart';

// Older batches may not have recorded a timestamp. Never invent a send time.
String? _turnTime(BuildContext context, StudioRow batch) {
  final raw = batch['createdAt'];
  final date = switch (raw) {
    int ms when ms >= -8640000000000000 && ms <= 8640000000000000 =>
      DateTime.fromMillisecondsSinceEpoch(ms),
    String iso => DateTime.tryParse(iso)?.toLocal(),
    _ => null,
  };
  return date == null ? null : TimeOfDay.fromDateTime(date).format(context);
}

class _PromptTurn extends StatefulWidget {
  const _PromptTurn({required this.page, required this.batch});

  final _StudioPageState page;
  final StudioRow batch;

  @override
  State<_PromptTurn> createState() => _PromptTurnState();
}

class _PromptTurnState extends State<_PromptTurn> {
  static const _lines = 5;
  static const _inset = 15.0;
  bool _expanded = false;

  @override
  void didUpdateWidget(_PromptTurn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.batch['id'] != widget.batch['id'] ||
        oldWidget.batch['prompt'] != widget.batch['prompt']) {
      _expanded = false;
    }
  }

  Future<void> _copy(String prompt) => widget.page.guard(() async {
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(widget.page.l('已复制完整提示词', 'Full prompt copied'))),
    );
  });

  @override
  Widget build(BuildContext context) {
    final page = widget.page, batch = widget.batch;
    final prompt = batch['prompt'] as String? ?? '';
    final refs = studioRefs(batch);
    final time = _turnTime(context, batch);
    final theme = Theme.of(context), colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final style = DefaultTextStyle.of(context).style.merge(
      theme.textTheme.bodyMedium?.copyWith(
        color: dark ? colors.onSurface : colors.onPrimary,
        height: 1.55,
      ),
    );
    final actionStyle = TextButton.styleFrom(
      foregroundColor: colors.onSurfaceVariant,
      textStyle: theme.textTheme.labelSmall,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(0, 32),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth * .88).clamp(0.0, 620.0).toDouble();
        final textWidth = (width - 2 * _inset).clamp(0.0, width).toDouble();
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        final locale = Localizations.localeOf(context);
        final span = TextSpan(text: prompt, style: style);
        // Measure the same paragraph that we paint; character counts miss both
        // explicit line breaks and wrapping changes caused by width or text scale.
        final painter = TextPainter(
          text: span,
          textDirection: direction,
          textScaler: scaler,
          locale: locale,
          maxLines: _lines,
          ellipsis: '…',
        )..layout(maxWidth: textWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();
        final collapsed = overflows && !_expanded;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (refs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < refs.length; i++)
                      _historyReference(page, refs[i], i),
                  ],
                ),
              ),
            Container(
              constraints: BoxConstraints(maxWidth: width),
              padding: const EdgeInsets.symmetric(
                horizontal: _inset,
                vertical: 11,
              ),
              decoration: BoxDecoration(
                color: dark ? colors.surfaceContainerHighest : colors.primary,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(17),
                  topRight: Radius.circular(17),
                  bottomLeft: Radius.circular(17),
                  bottomRight: Radius.circular(5),
                ),
              ),
              child: RichText(
                text: span,
                textDirection: direction,
                locale: locale,
                textScaler: scaler,
                maxLines: collapsed ? _lines : null,
                overflow: collapsed ? TextOverflow.ellipsis : TextOverflow.clip,
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 2,
              children: [
                if (time != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      time,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                TextButton.icon(
                  style: actionStyle,
                  onPressed: () => _copy(prompt),
                  icon: const Icon(Icons.copy, size: 14),
                  label: Text(page.l('复制', 'Copy')),
                ),
                TextButton.icon(
                  style: actionStyle,
                  onPressed: page.c.hasRecovery || page.submitting
                      ? null
                      : () => page.reset(batch),
                  icon: const Icon(Icons.replay, size: 15),
                  label: Text(page.l('重置', 'Reuse prompt')),
                ),
                if (overflows)
                  TextButton.icon(
                    style: actionStyle.copyWith(
                      foregroundColor: WidgetStatePropertyAll(colors.tertiary),
                      side: WidgetStatePropertyAll(
                        BorderSide(
                          color: colors.tertiary.withValues(alpha: .4),
                        ),
                      ),
                    ),
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 16,
                    ),
                    label: Text(
                      _expanded
                          ? page.l('收起', 'Collapse')
                          : page.l('显示更多', 'Read more'),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ReplyHeader extends StatelessWidget {
  const _ReplyHeader({
    required this.page,
    required this.batch,
    required this.itemCount,
  });

  final int itemCount;

  final _StudioPageState page;
  final StudioRow batch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final label = [batch['providerName'], batch['model']]
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .join(' · ');
    final time = _turnTime(context, batch);
    final meta = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Padding(
      padding: EdgeInsets.zero,
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const IrisMark(size: 24),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  'Iris',
                  style: TextStyle(
                    fontFamily: 'Instrument',
                    fontSize: 24,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (label.isNotEmpty)
            Tooltip(
              message: page.l('生成模型：$label', 'Generation model: $label'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border.all(color: colors.outlineVariant),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  label,
                  style: meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          if (itemCount > 1)
            Text(page.l('共 $itemCount 张', '$itemCount images'), style: meta),
          if (time != null) Text(time, style: meta),
        ],
      ),
    );
  }
}
