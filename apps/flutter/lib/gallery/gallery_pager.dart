part of 'gallery_page.dart';

class _GalleryPager extends StatelessWidget {
  const _GalleryPager({
    required this.current,
    required this.pages,
    required this.onPage,
  });
  final int current, pages;
  final ValueChanged<int> onPage;

  Future<void> jump(BuildContext context) async {
    final field = GlobalKey<FormFieldState<String>>();
    final number = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        void submit() {
          final state = field.currentState!;
          if (state.validate()) {
            Navigator.pop(ctx, int.parse(state.value!.trim()));
          }
        }

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text(
                  tr(ctx, '跳转到指定页', 'Go to page'),
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                TextFormField(
                  key: field,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.go,
                  decoration: InputDecoration(
                    labelText: tr(ctx, '页码', 'Page number'),
                    hintText: '1 – $pages',
                  ),
                  validator: (input) {
                    final value = int.tryParse(input?.trim() ?? '', radix: 10);
                    return value == null || value < 1 || value > pages
                        ? tr(
                            ctx,
                            '请输入 1 到 $pages 之间的页码',
                            'Enter a page from 1 to $pages',
                          )
                        : null;
                  },
                  onFieldSubmitted: (_) => submit(),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: submit,
                    child: Text(tr(ctx, '跳转', 'Go')),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (number != null && context.mounted) onPage(number);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final count = math.min(
      pages,
      MediaQuery.sizeOf(context).width >= 390 ? 5 : 3,
    );
    final start = (current - count ~/ 2).clamp(1, pages - count + 1);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: tr(context, '上一页', 'Previous page'),
                icon: const Icon(Icons.chevron_left),
                onPressed: current > 1 ? () => onPage(current - 1) : null,
              ),
              for (var i = start; i < start + count; i++)
                Semantics(
                  selected: current == i,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: current == i
                          ? cs.onPrimary
                          : cs.onSurface,
                      backgroundColor: current == i ? cs.primary : null,
                      minimumSize: const Size(36, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => onPage(i),
                    child: Text('$i'),
                  ),
                ),
              IconButton(
                tooltip: tr(context, '下一页', 'Next page'),
                icon: const Icon(Icons.chevron_right),
                onPressed: current < pages ? () => onPage(current + 1) : null,
              ),
            ],
          ),
          Tooltip(
            message: tr(context, '跳转到指定页', 'Go to page'),
            child: TextButton.icon(
              onPressed: () => jump(context),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: Text(tr(context, '共 $pages 页', '$pages pages')),
            ),
          ),
        ],
      ),
    );
  }
}
