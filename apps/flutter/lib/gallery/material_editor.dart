part of 'gallery_page.dart';

Future<bool> _confirm(
  BuildContext context,
  String title,
  String body,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, '取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

extension _ManageMaterials on _GalleryPageState {
  Future<void> deleteMaterial(GalleryItem item) async {
    if (!await _confirm(
      context,
      t('从图库删除？', 'Remove from materials?'),
      t('已使用的参考图和作品不会被删除。', 'Existing references and artworks will be kept.'),
      t('删除', 'Remove'),
    )) {
      return;
    }
    await repo.remove(item.id);
    favorites.remove(item.favoriteKey);
    if (selected[kind]?.id == item.id) selected.remove(kind);
  }

  Future<void> editMaterial([GalleryItem? item]) async {
    var name = item?.name ?? '', description = item?.description ?? '';
    final form = GlobalKey<FormState>();
    FocusScope.of(context).unfocus();
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) {
        final theme = Theme.of(ctx), cs = theme.colorScheme;
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(ctx, true);
        }

        final action = item == null
            ? t('选择图片', 'Choose image')
            : t('保存', 'Save');
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            spacing: 10,
                            children: [
                              Expanded(
                                child: Text(
                                  item == null
                                      ? t('上传素材', 'Add material')
                                      : t('编辑素材', 'Edit material'),
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: cs.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    _kindName(ctx, kind),
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: cs.tertiary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (item == null) ...[
                            const SizedBox(height: 8),
                            Text(
                              t(
                                '仅保存在本机，单张不超过 20 MiB。',
                                'Stored on this device. Up to 20 MiB per image.',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: 22),
                          TextFormField(
                            initialValue: name,
                            maxLength: 60,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: t('名称', 'Name'),
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              hintText: item == null
                                  ? t('默认使用文件名', 'Defaults to file name')
                                  : null,
                              fillColor: cs.surfaceContainerLow,
                            ),
                            onChanged: (v) => name = v,
                            validator: (v) =>
                                item != null && name.trim().isEmpty
                                ? t('请输入名称', 'Enter a name')
                                : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            initialValue: description,
                            maxLength: 600,
                            minLines: 3,
                            maxLines: 5,
                            decoration: InputDecoration(
                              labelText: t('描述（可选）', 'Description (optional)'),
                              alignLabelWithHint: true,
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              hintText: t('描述这张素材的特点', 'Describe the material'),
                              fillColor: cs.surfaceContainerLow,
                            ),
                            onChanged: (v) => description = v,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Row(
                    spacing: 12,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(t('取消', 'Cancel')),
                      ),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: submit,
                          icon: Icon(
                            item == null
                                ? Icons.add_photo_alternate_outlined
                                : Icons.check,
                            size: 19,
                          ),
                          label: Text(action),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (added != true || !mounted) return;
    if (item != null) {
      await repo.edit(item.id, name, description);
      if (selected[kind]?.id == item.id) {
        selected[kind] = repo.uploads.firstWhere((e) => e.id == item.id);
      }
      return;
    }
    final studio = widget.studio;
    final token = await studio.beginGalleryPicker(kind, name, description);
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (_) {
      await studio.cancelPicker(token);
      throw const StudioError('picker');
    }
    await studio.finishPicker(token, [if (picked != null) File(picked.path)]);
    if (mounted && picked != null) {
      filter(() {
        favoritesOnly = false;
        mine = true;
        search.clear();
        filters.clear();
      });
    }
  }
}
