import 'package:material_ui/material_ui.dart';

import 'lang.dart';

Future<String?> askSessionTitle(BuildContext context, String current) {
  var name = current;
  final form = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      void save() {
        if (form.currentState!.validate()) Navigator.pop(ctx, name.trim());
      }

      final label = tr(ctx, '新名称', 'New name');
      return Dialog(
        constraints: const BoxConstraints.tightFor(width: 360),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ExcludeSemantics(
                  child: Text(label, style: Theme.of(ctx).textTheme.labelLarge),
                ),
              ),
              const SizedBox(height: 8),
              Form(
                key: form,
                child: Semantics(
                  label: label,
                  child: TextFormField(
                    key: const ValueKey('history-rename-input'),
                    initialValue: current,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onChanged: (v) => name = v,
                    onFieldSubmitted: (_) => save(),
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? tr(ctx, '名称不能为空。', 'Enter a name.')
                        : null,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  _cancel(ctx),
                  FilledButton(
                    key: const ValueKey('history-rename-save'),
                    onPressed: save,
                    child: Text(tr(ctx, '保存', 'Save')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget _cancel(BuildContext ctx) => TextButton(
  key: const ValueKey('history-dialog-cancel'),
  onPressed: () => Navigator.pop(ctx),
  child: Text(tr(ctx, '取消', 'Cancel')),
);

Future<bool?> confirmSessionRemoval(
  BuildContext context,
  String title,
) => showDialog<bool>(
  context: context,
  builder: (ctx) {
    final colors = Theme.of(ctx).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text(tr(ctx, '删除这个会话？', 'Delete this session?')),
      content: Text(
        tr(
          ctx,
          '“$title”将从历史中移除，作品库中的图片不会删除。排队项将停止；已发送的请求可能继续并计费，迟到的结果仍会入库。',
          '“$title” will be removed from history. Library images are kept. Queued items stop; sent requests may still run and be billed. Late results will still be saved.',
        ),
      ),
      actions: [
        _cancel(ctx),
        FilledButton(
          key: const ValueKey('history-delete-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr(ctx, '删除会话', 'Delete session')),
        ),
      ],
    );
  },
);
