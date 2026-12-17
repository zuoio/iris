part of 'providers.dart';

String providerMessage(BuildContext c, String code) {
  final (zh, en) = switch (code) {
    'baseUrl' => (
      '请输入有效 HTTPS 地址，不含账号、查询参数或片段。',
      'Enter an HTTPS URL without credentials, a query or a fragment.',
    ),
    'providerName' => (
      '供应商名称须为 1–60 个字符。',
      'Use 1–60 characters for the provider name.',
    ),
    'duplicateName' => (
      '已有同名供应商。',
      'A provider with this name already exists.',
    ),
    'providerLimit' => ('最多可保存 20 家供应商。', 'You can save up to 20 providers.'),
    'models' => (
      '填写 1–30 个不同模型 ID（不含空格，最多 120 字符）；显示名最多 80 字符。',
      'Enter 1–30 distinct model IDs (no spaces, up to 120 characters); labels can be up to 80 characters.',
    ),
    'keyRequired' => (
      '请填写此供应商的 API Key。',
      'Enter an API key for this provider.',
    ),
    'keyFormat' => ('请检查 API Key 格式。', 'Check the API key format.'),
    'editField' => (
      '请填写有效的参考图字段名，例如 image[]。',
      'Enter a valid reference field, such as image[].',
    ),
    'rpmSetting' => (
      '请输入 1–600 之间的整数作为每分钟请求数。',
      'Enter a whole number from 1 to 600 for requests per minute.',
    ),
    'timeoutSetting' => (
      '请输入 1–900 秒的超时时间。',
      'Enter a timeout from 1 to 900 seconds.',
    ),
    'providerUnavailable' => (
      '供应商已停用或不存在。',
      'This provider is disabled or no longer exists.',
    ),
    'modelUnavailable' => (
      '此供应商已不再提供原模型。',
      'This provider no longer has the original model.',
    ),
    'endpointChanged' => (
      '原供应商地址已更换，不能向新端点重试。',
      'The provider endpoint changed. Retry cannot use a different endpoint.',
    ),
    'credentialChanged' => (
      '凭据在发送前已更改。请重新尝试。',
      'The credential changed before sending. Try again.',
    ),
    'credentialUnavailable' => (
      '无法读取已保存密钥，请解锁设备或替换密钥。',
      'Cannot read the saved key. Unlock the device or replace the key.',
    ),
    'upstreamAuth' => (
      '鉴权失败，请检查供应商密钥。',
      'Authentication failed. Check the provider key.',
    ),
    'upstreamEndpoint' => (
      '接口或模型不匹配，请检查地址。未跟随重定向。',
      'Endpoint or model mismatch. Check the address. Redirects are not followed.',
    ),
    'upstreamTimeout' => (
      '请求超时，请检查网络和超时设置。',
      'Request timed out. Check the network and timeout setting.',
    ),
    'upstreamRateLimit' => (
      '服务限流或额度不足，请稍后重试。',
      'Rate limit or quota reached. Try again later.',
    ),
    'upstreamRejected' => (
      '供应商拒绝了请求，请检查参数。',
      'The provider rejected this request. Check your settings.',
    ),
    'upstreamError' => (
      '供应商错误，无法确认是否完成。',
      'Provider error. Completion could not be confirmed.',
    ),
    'network' => (
      '无法连接供应商，请检查网络和地址。',
      'Cannot reach the provider. Check the connection and address.',
    ),
    'invalidRequest' => (
      '提示词或生成参数不正确。',
      'Check the prompt and generation parameters.',
    ),
    'reference' => (
      '参考图须为 PNG、JPEG、WebP 或 GIF，最多 4 张且每张不超过 20 MiB。',
      'Use up to four PNG, JPEG, WebP or GIF references, each at most 20 MiB.',
    ),
    'resultInterrupted' => (
      '已收到响应，但未能完整取得结果。',
      'A response arrived, but the result was interrupted.',
    ),
    'responseLimit' || 'imageDimensions' => (
      '结果超过本机的大小限制。',
      'The result exceeds this device’s size limit.',
    ),
    'invalidImage' => ('结果不是可读取的图片。', 'The result is not a readable image.'),
    'invalidResponse' || 'noImage' => (
      '供应商未返回可用的图片数据。',
      'The provider returned no usable image data.',
    ),
    'downloadFailed' => (
      '结果取图失败，可单独重试下载。',
      'Could not fetch the result. Retry the download separately.',
    ),
    'downloadExpired' || 'downloadUrl' || 'downloadUnavailable' => (
      '结果下载地址不可用。',
      'The result download address is unavailable.',
    ),
    'saveFailed' => (
      '图片写入失败，请检查可用空间。',
      'Could not write the image. Check free space.',
    ),
    'probeAuth' => (
      '已连接；模型接口拒绝鉴权。生图权限无法确认。',
      'Connected; the models endpoint rejected authorization. Images access is unconfirmed.',
    ),
    'probeListed' => (
      '已取得模型列表。此结果不验证生图权限。',
      'Model list received. This does not verify Images access.',
    ),
    'probeInconclusive' => (
      '已连接，模型列表和生图权限无法确认。',
      'Connected. Model availability and Images access are unconfirmed.',
    ),
    'probeOffline' => (
      '未取得探测结果，请检查网络和地址。',
      'No probe result. Check the connection and address.',
    ),
    _ => (
      '未能保存配置，请检查安全存储和可用空间。',
      'Configuration was not saved. Check secure storage and free space.',
    ),
  };
  return tr(c, zh, en);
}

class ProvidersPage extends StatelessWidget {
  const ProvidersPage({super.key, required this.providers, this.onSection});
  final ValueChanged<SettingsSection>? onSection;
  final ProviderService providers;
  void _edit(BuildContext c, [ProviderConfig? p]) =>
      Navigator.of(c, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => _Editor(service: providers, old: p),
          fullscreenDialog: true,
        ),
      );
  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => tr(context, zh, en);
    return Scaffold(
      appBar: AppBar(title: Text(t('设置', 'Settings'))),
      body: SafeArea(
        child: SettingsDirectory(
          section: SettingsSection.providers,
          onChange: onSection,
          child: ListenableBuilder(
            listenable: providers.store,
            builder: (c, _) {
              final entries = providers.entries;
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  IrisHeading(
                    kicker: 'MODEL PROVIDERS',
                    title: t('模型供应商', 'Model providers'),
                    detail: t(
                      '管理图像服务、密钥与可用模型。',
                      'Manage your endpoints, credentials and models.',
                    ),
                  ),
                  if (onSection != null && entries.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 8,
                          children: [
                            for (final entry in entries)
                              ActionChip(
                                label: Text(entry.name),
                                onPressed: () => _edit(c, entry),
                              ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  PaperPanel(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IrisEyebrow(t('接入服务', 'CONNECTION')),
                        const SizedBox(height: 7),
                        Text(
                          t(
                            '填写网页版使用的 HTTPS 地址与模型 ID，再在本机输入密钥。',
                            'Use the HTTPS address and model ID from your web studio, then enter your key on this device.',
                          ),
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            height: 1.55,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: entries.length < 20
                              ? () => _edit(c)
                              : null,
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(t('新增供应商', 'Add provider')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  IrisEyebrow(t('已配置的供应商', 'CONFIGURED PROVIDERS')),
                  const SizedBox(height: 8),
                  if (entries.isEmpty)
                    PaperPanel(
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        t(
                          '尚未配置模型。先添加一家供应商即可开始创作，无需 Iris 账号。',
                          'No models configured. Add a provider to start creating; no Iris account needed.',
                        ),
                      ),
                    ),
                  if (entries.isNotEmpty && entries.every((p) => !p.enabled))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        t('当前没有已启用的模型。', 'No models are currently enabled.'),
                      ),
                    ),
                  for (final p in entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => _edit(c, p),
                      title: Text(p.name),
                      subtitle: Text(
                        '${p.models.length} ${t('个模型', 'models')} · ${p.enabled ? t('已启用', 'Enabled') : t('已停用', 'Disabled')}',
                      ),
                      trailing: Semantics(
                        label: '${t('启用', 'Enable')} ${p.name}',
                        child: Switch(
                          value: p.enabled,
                          onChanged: (v) async {
                            try {
                              await providers.setEnabled(p.id, v);
                            } on GenerationFailure catch (e) {
                              if (c.mounted) {
                                ScaffoldMessenger.of(c).showSnackBar(
                                  SnackBar(
                                    content: Text(providerMessage(c, e.code)),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

Future<bool> _confirm(
  BuildContext c,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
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
