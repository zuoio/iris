part of 'page.dart';

class _GenerationFailure extends StatelessWidget {
  const _GenerationFailure({
    super.key,
    required this.size,
    required this.title,
    required this.detail,
    required this.diagnostic,
    required this.removed,
    required this.action,
    required this.onRetry,
  });

  final Size size;
  final String title, detail;
  final ProviderDiagnostic? diagnostic;
  final bool removed;
  final String? action;
  final VoidCallback onRetry;

  Future<void> _showDetails(BuildContext context, ProviderDiagnostic info) =>
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(
            info.status == null
                ? tr(ctx, '网络错误', 'Network error')
                : tr(ctx, '供应商响应', 'Provider response'),
          ),
          content: SelectableText(
            [
              if (info.status != null) 'HTTP ${info.status}',
              if (info.text.isNotEmpty)
                info.text
              else if (!info.truncated)
                tr(ctx, '（响应正文为空）', '(Empty response body)'),
              if (info.truncated) tr(ctx, '（仅显示部分响应）', '(Partial response)'),
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr(ctx, '关闭', 'Close')),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final accent = removed ? colors.onSurfaceVariant : colors.error;
    final cardBorder = accent.withValues(alpha: .24);
    final detailInk = Color.alphaBlend(
      colors.error.withValues(alpha: .35),
      colors.onSurfaceVariant,
    );
    final buttonStyle = OutlinedButton.styleFrom(
      backgroundColor: colors.surfaceContainerLowest,
      foregroundColor: colors.onSurface,
      side: BorderSide(color: colors.outlineVariant),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      minimumSize: const Size(0, 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
    final compact = size.width < 150;
    final padding = EdgeInsets.all(compact ? 8 : 14);
    final actions = [
      if (diagnostic case final info?)
        OutlinedButton(
          onPressed: () => _showDetails(context, info),
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: detailInk,
            overlayColor: detailInk,
            side: BorderSide(color: cardBorder),
          ).merge(buttonStyle),
          child: Text(
            tr(context, '查看错误详情', 'View error details'),
            textAlign: TextAlign.center,
          ),
        ),
      if (action case final label?)
        if (compact)
          OutlinedButton(
            onPressed: onRetry,
            style: buttonStyle,
            child: Text(label, textAlign: TextAlign.center),
          )
        else
          OutlinedButton.icon(
            onPressed: onRetry,
            style: buttonStyle,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: Text(label, textAlign: TextAlign.center),
          ),
    ];
    final message = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact) ...[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: accent.withValues(alpha: .15)),
            ),
            child: Icon(
              removed
                  ? Icons.image_not_supported_outlined
                  : Icons.error_outline_rounded,
              size: 19,
              color: accent,
            ),
          ),
          const SizedBox(width: 11),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return ClipRRect(
      borderRadius: _replyCorners,
      child: Container(
        width: size.width,
        height: size.height,
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            accent.withValues(alpha: .045),
            colors.surfaceContainerLow,
          ),
          border: Border(bottom: BorderSide(color: cardBorder)),
        ),
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            primary: false,
            padding: padding,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (box.maxHeight - padding.vertical).clamp(
                  0.0,
                  box.maxHeight,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  message,
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    if (compact)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: actions,
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 8,
                        children: [
                          for (final button in actions) Flexible(child: button),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
