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
      heightFactor: 0.92,
      child: StatefulBuilder(
        builder: (ctx, refresh) {
          final cs = Theme.of(ctx).colorScheme;
          StudioRow changes() => {
            for (final f in fields)
              if (draft[f] != original[f]) f: draft[f],
          };
          if (!positioned && target != 'ratio') {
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
                      '已保存的画布设置不会改变。',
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

          final type = Theme.of(ctx).textTheme;
          final ratio = draft['ratio'] as String;
          final resolution = draft['resolution'] as String;
          final count = draft['count'] as int;
          final scaler = MediaQuery.textScalerOf(ctx);
          String pixels(String res) =>
              '${studioSize(ratio, res).replaceFirst('x', ' × ')} px';
          String sectionHint(String field) => switch (field) {
            'ratio' => ratio,
            'resolution' => pixels(resolution),
            'quality' => p.l('按需选择', 'As needed'),
            _ => p.l('$count 张', '$count ${count == 1 ? 'image' : 'images'}'),
          };

          Widget sectionBody(String field, String title, Widget content) =>
              KeyedSubtree(
                key: target == field ? anchor : null,
                child: Padding(
                  key: ValueKey('studio-section-$field'),
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (field != 'ratio') ...[
                        const Divider(),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(title, style: type.titleSmall),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              sectionHint(field),
                              textAlign: TextAlign.right,
                              style: type.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      content,
                    ],
                  ),
                ),
              );

          Widget choice(
            String field,
            Object value,
            Widget child, {
            bool segment = false,
          }) {
            final selected = draft[field] == value;
            return Semantics(
              selected: selected,
              child: OutlinedButton(
                key: ValueKey('studio-option-$field-$value'),
                onPressed: () => refresh(() => draft[field] = value),
                style: OutlinedButton.styleFrom(
                  backgroundColor: selected
                      ? cs.surfaceContainerHigh
                      : Colors.transparent,
                  foregroundColor: selected
                      ? cs.onSurface
                      : cs.onSurfaceVariant,
                  textStyle: const TextStyle(fontWeight: FontWeight.normal),
                  side: BorderSide(
                    color: selected ? cs.outline : Colors.transparent,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(segment ? 8 : 12),
                  ),
                  minimumSize: const Size(0, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.symmetric(
                    horizontal: field == 'resolution' ? 12 : 3,
                    vertical: segment ? 6 : 9,
                  ),
                ),
                child: child,
              ),
            );
          }

          Widget segments<T extends Object>(
            String field,
            List<T> values,
            String Function(T) label,
          ) => DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: _CanvasCells(
                gap: 2,
                children: [
                  for (final value in values)
                    choice(
                      field,
                      value,
                      Text(label(value), textAlign: TextAlign.center),
                      segment: true,
                    ),
                ],
              ),
            ),
          );

          String description(String value) => switch (value) {
            '1k' => p.l('快速探索', 'Quick studies'),
            '2k' => p.l('高清细节', 'High detail'),
            _ => p.l('超清输出', 'Ultra HD'),
          };
          Widget resolutionRow(String value) => choice(
            'resolution',
            value,
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(value.toUpperCase(), style: type.bodyMedium),
                          Text(
                            description(value),
                            style: type.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        studioSize(ratio, value).replaceFirst('x', ' × '),
                        style: type.labelMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 20,
                  child: resolution == value
                      ? Icon(Icons.check, color: cs.tertiary, size: 20)
                      : null,
                ),
              ],
            ),
          );
          final header = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const IrisEyebrow('CANVAS'),
                        const SizedBox(height: 4),
                        Text(
                          p.l('画布设置', 'Canvas settings'),
                          style: type.titleLarge,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: p.l('关闭', 'Close'),
                    onPressed: dismiss,
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
            ],
          );
          final body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              sectionBody(
                'ratio',
                p.l('画幅比例', 'Aspect ratio'),
                _CanvasCells(
                  children: [
                    for (final value in studioRatios)
                      choice(
                        'ratio',
                        value,
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _RatioGlyph(
                              value,
                              color: ratio == value
                                  ? cs.tertiary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(height: 4),
                            Text(value),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              sectionBody(
                'resolution',
                p.l('分辨率', 'Resolution'),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final value in studioResolutions) ...[
                      if (value != studioResolutions.first)
                        const SizedBox(height: 6),
                      resolutionRow(value),
                    ],
                  ],
                ),
              ),
              sectionBody(
                'quality',
                p.l('质量', 'Quality'),
                segments<String>(
                  'quality',
                  studioQualities,
                  (v) => _quality(ctx, v),
                ),
              ),
              sectionBody(
                'count',
                p.l('张数', 'Batch size'),
                segments<int>('count', const [1, 2, 3, 4], (v) => '$v'),
              ),
              const SizedBox(height: 18),
            ],
          );
          final footer = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(
                      p.l('预计输出', 'Estimated output'),
                      style: type.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${pixels(resolution)} · ${p.l('$count 张', '$count ${count == 1 ? 'image' : 'images'}')}',
                      style: type.titleSmall,
                    ),
                  ],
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
                      child: Text(p.l('应用', 'Apply')),
                    ),
                  ),
                ],
              ),
            ],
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
                child: LayoutBuilder(
                  builder: (ctx, bounds) {
                    // On short screens or with enlarged text the actions scroll too.
                    if (bounds.maxHeight < 420 ||
                        scaler.scale(16) > 24 ||
                        bounds.maxWidth < 280) {
                      return SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [header, body, footer],
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        Expanded(child: SingleChildScrollView(child: body)),
                        footer,
                      ],
                    );
                  },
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

class _CanvasCells extends StatelessWidget {
  const _CanvasCells({required this.children, this.gap = 8});
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, bounds) {
      final minWidth = MediaQuery.textScalerOf(ctx).scale(14) * 4.2;
      final columns = ((bounds.maxWidth + gap) / (minWidth + gap))
          .floor()
          .clamp(1, 4);
      final width = (bounds.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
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
      dimension: 28,
      child: Center(
        child: SizedBox(
          width: aspect < 1 ? 28 * aspect : 28,
          height: aspect > 1 ? 28 / aspect : 28,
          child: DecoratedBox(
            key: ValueKey('glyph-$ratio'),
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
