part of 'page.dart';

String _quality(BuildContext ctx, String value) => switch (value) {
  'auto' => tr(ctx, '自动', 'Auto'),
  'low' => tr(ctx, '快速', 'Low'),
  'medium' => tr(ctx, '标准', 'Medium'),
  _ => tr(ctx, '精细', 'High'),
};
String _error(BuildContext ctx, String code) {
  final pair = studioErrorText(code);
  return pair == null ? providerMessage(ctx, code) : tr(ctx, pair.$1, pair.$2);
}

Future<void> _options(_StudioPageState p) async {
  p.focus.unfocus();
  final c = p.c;
  final original = c.settings;
  final s = {...original};
  var confirming = false;
  final result = await showModalBottomSheet<StudioRow>(
    useRootNavigator: true,
    context: p.context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: 0.88,
      child: StatefulBuilder(
        builder: (ctx, refresh) {
          Widget section(String title, List<Widget> content) => Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(ctx).textTheme.titleSmall),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: content),
              ],
            ),
          );
          Widget choice(
            String key,
            List<dynamic> options,
            String Function(dynamic) label,
          ) => Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final o in options)
                ChoiceChip(
                  label: Text(label(o)),
                  selected: s[key] == o,
                  onSelected: (_) => refresh(() => s[key] = o),
                ),
            ],
          );
          final dirty = original.entries.any((e) => s[e.key] != e.value);
          Future<void> dismiss() async {
            if (confirming) return;
            confirming = true;
            try {
              if (!dirty ||
                  await p.ask(
                    p.l('放弃参数修改？', 'Discard setting changes?'),
                    p.l(
                      '已保存的创作参数不会改变。',
                      'Previously saved settings will not change.',
                    ),
                    p.l('放弃修改', 'Discard changes'),
                  )) {
                if (ctx.mounted) Navigator.pop(ctx);
              }
            } finally {
              confirming = false;
            }
          }

          return PopScope<StudioRow>(
            canPop: !dirty,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) unawaited(dismiss());
            },
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                children: [
                  IrisHeading(
                    kicker: 'GENERATION SETTINGS',
                    title: p.l('创作参数', 'Generation settings'),
                  ),
                  const SizedBox(height: 18),
                  for (final provider in c.providers.entries.where(
                    (v) => v.enabled && v.models.isNotEmpty,
                  ))
                    section(provider.name, [
                      for (final m in provider.models)
                        ChoiceChip(
                          label: Text(
                            provider.labelFor(m) == m
                                ? m
                                : '${provider.labelFor(m)} · $m',
                          ),
                          selected:
                              s['providerId'] == provider.id && s['model'] == m,
                          onSelected: (_) => refresh(() {
                            s['providerId'] = provider.id;
                            s['model'] = m;
                          }),
                        ),
                    ]),
                  section(p.l('画幅比例', 'Aspect ratio'), [
                    choice('ratio', studioRatios, (o) => o),
                  ]),
                  section(p.l('分辨率', 'Resolution'), [
                    choice(
                      'resolution',
                      studioResolutions,
                      (o) => (o as String).toUpperCase(),
                    ),
                  ]),
                  section(p.l('质量', 'Quality'), [
                    choice('quality', studioQualities, (o) => _quality(ctx, o)),
                  ]),
                  section(p.l('生成数量', 'Batch size'), [
                    choice('count', [1, 2, 3, 4], (o) => '$o'),
                  ]),
                  Text(
                    '${p.l('请求尺寸', 'Request size')}: ${studioSize(s['ratio'], s['resolution'])}',
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, s),
                    child: Text(p.l('应用参数', 'Apply settings')),
                  ),
                  TextButton(
                    onPressed: dismiss,
                    child: Text(p.l('取消', 'Cancel')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
  if (result != null && p.mounted) await p.guard(() => c.setSettings(result));
}
