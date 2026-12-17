part of 'controller.dart';

(String, String)? studioErrorText(String code) => switch (code) {
  'cleanup' => (
    '内容已更新，部分未引用的文件将在稍后清理。',
    'Content updated. Some unused files still need cleanup.',
  ),
  'missingResult' => (
    '本机没有找到可恢复的结果文件。',
    'No recoverable result file was found on this device.',
  ),
  'protectedDraft' => (
    '先恢复或丢弃已有草稿。',
    'Restore or discard the saved draft first.',
  ),
  'draftChanged' => ('当前草稿已更改，请重新操作。', 'The active draft changed. Try again.'),
  'backgroundUnavailable' => (
    'Android 无法启动后台生图服务。回到创作台后重试；这次请求尚未发送。',
    'Android could not start the background service. Return to Studio and try again. The request was not sent.',
  ),
  'busy' => ('任务正在处理中。', 'A task is already in progress.'),
  'provider' => (
    '原供应商或模型不可用，请检查供应商设置。',
    'The original provider or model is unavailable. Check provider settings.',
  ),
  'endpoint' => (
    '供应商地址已更改，不能重试到其他端点。',
    'The original endpoint changed. Retry cannot switch endpoints.',
  ),
  'settings' => (
    '参数无效，请重新选择。',
    'Invalid generation settings. Choose them again.',
  ),
  'title' => ('名称不能为空。', 'Enter a name.'),
  'format' => (
    '仅可使用 PNG、JPEG、WebP、GIF 参考图。',
    'Use a PNG, JPEG, WebP, or GIF reference.',
  ),
  'missingFile' => (
    '参考图文件不存在，请重新选择。',
    'The reference file is missing. Pick it again.',
  ),
  'fileSize' => (
    '参考图不能为空或超过 20 MiB。',
    'A reference must be nonempty and at most 20 MiB.',
  ),
  'preparing' => (
    '请等待素材准备完成，失败的图片可重试或移除。',
    'Wait for materials to load. Retry or remove failed images.',
  ),
  'refLimit' => ('每次最多使用 4 张参考图。', 'Use at most four references per request.'),
  'prompt' => (
    '提示词不能为空，且不能超过 32,000 个 UTF-16 单元。',
    'Enter a nonblank prompt of at most 32,000 UTF-16 units.',
  ),
  'storage' => (
    '未能完成本地读写。请检查可用空间并重试。',
    'Local storage failed. Check free space and retry.',
  ),
  'billing' => (
    '重试可能再次计费，需要确认。',
    'Confirm the possible second charge before retrying.',
  ),
  'interrupted' => (
    '应用关闭前未能确认供应商结果。',
    'The app closed before the provider result was confirmed.',
  ),
  'download' => (
    '原下载地址已失效，不会自动重新生成。',
    'The download is no longer available. Generation will not restart automatically.',
  ),
  'badImage' => ('结果不是有效图片。', 'The result is not a valid image.'),
  'picker' => (
    '读取图片失败。请检查权限并重新选择。',
    'Could not access photos. Check permissions and pick again.',
  ),
  _ => null,
};
