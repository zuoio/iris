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
    if (selected[kind]?.id == item.id) selected.remove(kind);
    await repo.remove(item.id);
  }

  Future<void> editMaterial([GalleryItem? item]) async {
    var name = item?.name ?? '', description = item?.description ?? '';
    final form = GlobalKey<FormState>();
    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          item == null ? t('上传素材', 'Add material') : t('编辑素材', 'Edit material'),
        ),
        content: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (item == null)
                Text(
                  t(
                    '${_kindName(ctx, kind)} · 仅保存在本机，单张不超过 20 MiB。',
                    '${_kindName(ctx, kind)} · Stored on this device. Up to 20 MiB.',
                  ),
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              TextFormField(
                initialValue: name,
                maxLength: 60,
                decoration: InputDecoration(
                  labelText: t('名称', 'Name'),
                  hintText: item == null
                      ? t('默认使用文件名', 'Defaults to file name')
                      : null,
                ),
                onChanged: (v) => name = v,
                validator: (v) => item != null && name.trim().isEmpty
                    ? t('请输入名称', 'Enter a name')
                    : null,
              ),
              TextFormField(
                initialValue: description,
                maxLength: 600,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: t('描述（可选）', 'Description (optional)'),
                ),
                onChanged: (v) => description = v,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: Text(
              item == null ? t('选择图片', 'Choose image') : t('保存', 'Save'),
            ),
          ),
        ],
      ),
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
        mine = true;
        search.clear();
        filters.clear();
      });
    }
  }
}
