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

Future<void> _selectModel(_StudioPageState p) async {
  p.focus.unfocus();
  final c = p.c;
  final settings = c.settings;
  final providers = c.providers.entries.where(
    (v) => v.enabled && v.models.isNotEmpty,
  );
  final result = await showModalBottomSheet<StudioRow>(
    useRootNavigator: true,
    context: p.context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * .8,
        ),
        child: SafeArea(
          top: false,
          child: ListView(
            key: const ValueKey('studio-model-sheet'),
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            children: [
              IrisHeading(
                kicker: 'IMAGE MODEL',
                title: tr(ctx, '选择模型', 'Select model'),
                action: IconButton(
                  tooltip: tr(ctx, '关闭', 'Close'),
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
              ),
              if (providers.isEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  tr(
                    ctx,
                    '暂无可用模型，请先为供应商添加模型并启用。',
                    'No models available. Add a model and enable its provider first.',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const ValueKey('studio-model-configure'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    p.context.push('/settings/providers');
                  },
                  child: Text(tr(ctx, '配置供应商', 'Configure providers')),
                ),
              ],
              for (final provider in providers) ...[
                Padding(
                  key: ValueKey('studio-provider-${provider.id}'),
                  padding: const EdgeInsets.only(top: 18, bottom: 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.hub_outlined,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            provider.name,
                            style: Theme.of(ctx).textTheme.titleSmall,
                          ),
                        ),
                      ),
                      Text(
                        tr(
                          ctx,
                          '${provider.models.length} 个模型',
                          '${provider.models.length} ${provider.models.length == 1 ? 'model' : 'models'}',
                        ),
                        style: Theme.of(ctx).textTheme.labelSmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                for (final model in provider.models)
                  Builder(
                    builder: (ctx) {
                      final selected =
                          settings['providerId'] == provider.id &&
                          settings['model'] == model;
                      return ListTile(
                        key: ValueKey('studio-model-${provider.id}:$model'),
                        selected: selected,
                        selectedColor: cs.onSecondaryContainer,
                        selectedTileColor: cs.secondaryContainer,
                        textColor: cs.onSurface,
                        tileColor: cs.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        title: Text(provider.labelFor(model)),
                        subtitle: provider.labelFor(model) == model
                            ? null
                            : Text(model),
                        trailing: selected
                            ? Icon(
                                Icons.check_circle,
                                size: 20,
                                color: cs.tertiary,
                              )
                            : null,
                        onTap: () => Navigator.pop(ctx, {
                          'providerId': provider.id,
                          'model': model,
                        }),
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
      );
    },
  );
  if (result != null && p.mounted) await p.guard(() => c.setSettings(result));
}

Future<void> _options(_StudioPageState p, {String section = 'ratio'}) async {
  p.focus.unfocus();
  final c = p.c;
  final original = c.settings;
  final draft = {...original};
  const fields = ['ratio', 'resolution', 'quality', 'count'];
  final target = fields.contains(section) ? section : 'ratio';
  final anchor = GlobalKey();
  var positioned = false, confirming = false;
  final result = await showModalBottomSheet<StudioRow>(
    useRootNavigator: true,
    context: p.context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    showDragHandle: false,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: 0.88,
      child: StatefulBuilder(
        builder: (ctx, refresh) {
          final cs = Theme.of(ctx).colorScheme;
          StudioRow changes() => {
            for (final f in fields)
              if (draft[f] != original[f]) f: draft[f],
          };
          if (!positioned) {
            positioned = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final group = anchor.currentContext;
              if (group != null) Scrollable.ensureVisible(group);
            });
          }
          Future<void> dismiss() async {
            if (confirming) return;
            confirming = true;
            try {
              if (changes().isEmpty ||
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

          Widget group<T extends Object>(
            String field,
            String title,
            List<T> values,
            String Function(T) label,
          ) => KeyedSubtree(
            key: target == field ? anchor : null,
            child: Padding(
              key: ValueKey('studio-section-$field'),
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(ctx).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final value in values)
                        ChoiceChip(
                          key: ValueKey('studio-option-$field-$value'),
                          selected: draft[field] == value,
                          backgroundColor: cs.surfaceContainerLow,
                          selectedColor: cs.primary,
                          checkmarkColor: cs.onPrimary,
                          labelStyle: TextStyle(
                            color: draft[field] == value
                                ? cs.onPrimary
                                : cs.onSurface,
                          ),
                          label: field != 'ratio'
                              ? Text(label(value))
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _RatioGlyph(
                                      label(value),
                                      color: draft[field] == value
                                          ? cs.onPrimary
                                          : cs.onSurface,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(label(value)),
                                  ],
                                ),
                          onSelected: (_) =>
                              refresh(() => draft[field] = value),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
          return PopScope<StudioRow>(
            canPop: changes().isEmpty,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) unawaited(dismiss());
            },
            child: SafeArea(
              key: const ValueKey('studio-options-sheet'),
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    IrisHeading(
                      kicker: 'GENERATION SETTINGS',
                      title: p.l('创作参数', 'Generation settings'),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            group(
                              'ratio',
                              p.l('画幅比例', 'Aspect ratio'),
                              studioRatios,
                              (v) => v,
                            ),
                            group(
                              'resolution',
                              p.l('分辨率', 'Resolution'),
                              studioResolutions,
                              (v) => v.toUpperCase(),
                            ),
                            group(
                              'quality',
                              p.l('质量', 'Quality'),
                              studioQualities,
                              (v) => _quality(ctx, v),
                            ),
                            group('count', p.l('生成数量', 'Batch size'), const [
                              1,
                              2,
                              3,
                              4,
                            ], (v) => '$v'),
                          ],
                        ),
                      ),
                    ),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '${p.l('请求尺寸', 'Request size')}: ${studioSize(draft['ratio'], draft['resolution'])}',
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            key: const ValueKey('studio-options-cancel'),
                            onPressed: dismiss,
                            child: Text(p.l('取消', 'Cancel')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            key: const ValueKey('studio-options-apply'),
                            onPressed: () => Navigator.pop(ctx, changes()),
                            child: Text(p.l('确认', 'Apply settings')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  if (p.mounted && result != null && result.isNotEmpty) {
    await p.guard(() => c.setSettings(result));
  }
}

class _RatioGlyph extends StatelessWidget {
  const _RatioGlyph(this.ratio, {required this.color});
  final String ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final sides = ratio.split(':');
    final aspect = int.parse(sides.first) / int.parse(sides.last);
    return SizedBox.square(
      dimension: 22,
      child: Center(
        child: SizedBox(
          width: aspect < 1 ? 22 * aspect : 22,
          height: aspect > 1 ? 22 / aspect : 22,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: color, width: 1.5),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}
