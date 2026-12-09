import 'package:material_ui/material_ui.dart';

import '../core/identity.dart';
import '../core/lang.dart';
import 'controller.dart';

class GenerationQueuePage extends StatelessWidget {
  const GenerationQueuePage({super.key, required this.studio, this.leading});

  final StudioController studio;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: leading,
      title: Text(tr(context, '生图队列', 'Generation queue')),
    ),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: studio,
        builder: (context, _) {
          final entries = studio.generationQueue;
          if (entries.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr(
                    context,
                    '当前没有正在执行或排队的生图任务。',
                    'No image requests are running or waiting.',
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            );
          }
          final running = entries
              .where((item) => item.status != 'queued')
              .toList();
          final waiting = entries
              .where((item) => item.status == 'queued')
              .toList();
          return CustomScrollView(
            slivers: [
              for (final (label, group) in [
                (tr(context, '正在执行', 'Running'), running),
                (tr(context, '等待中', 'Waiting'), waiting),
              ]) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
                    child: Semantics(
                      header: true,
                      child: IrisEyebrow('$label · ${group.length}'),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.builder(
                    itemCount: group.length,
                    itemBuilder: (_, i) => _QueueCard(item: group[i]),
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
            ],
          );
        },
      ),
    ),
  );
}

class _QueueCard extends StatelessWidget {
  const _QueueCard({required this.item});

  final GenerationQueueItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = item.status == 'queued';
    final state = switch (item.status) {
      'sending' => tr(context, '正在生成', 'Generating'),
      'saving' => tr(context, '正在保存', 'Saving'),
      'downloading' => tr(context, '正在下载', 'Downloading'),
      _ => tr(context, '排队中', 'Queued'),
    };
    final meta = [
      item.providerName,
      item.model,
    ].where((text) => text.isNotEmpty).join(' · ');
    return Padding(
      key: ValueKey('queue-item-${item.id}'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Icon(
                waiting
                    ? Icons.hourglass_empty_rounded
                    : Icons.auto_awesome_outlined,
                color: waiting
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.tertiary,
                size: 20,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      '$state · ${item.position} / ${item.count}',
                      style: theme.textTheme.labelMedium,
                    ),
                    Text(
                      item.prompt,
                      style: theme.textTheme.bodyMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
