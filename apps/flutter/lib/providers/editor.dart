part of 'providers.dart';

class _Editor extends StatefulWidget {
  const _Editor({required this.service, this.old});
  final ProviderService service;
  final ProviderConfig? old;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _name = TextEditingController(),
      _url = TextEditingController(),
      _key = TextEditingController(),
      _modelInput = TextEditingController(),
      _field = TextEditingController(),
      _timeout = TextEditingController(),
      _rpm = TextEditingController();
  // Map order is the order shown in the model menu after saving.
  final _models = <String, String>{};
  static const _limit = 30;
  bool _enabled = true, _reveal = false, _confirming = false;
  bool _writing = false, _fetching = false;
  String? _error, _modelError, _fetchMessage;
  bool get _busy => _writing || _fetching;
  bool get _retainKey => widget.service.canReuseKey(widget.old, _url.text);
  bool get _hasKey => _key.text.trim().isNotEmpty || _retainKey;
  bool get _canSave =>
      !_busy &&
      _hasKey &&
      _name.text.trim().isNotEmpty &&
      _url.text.trim().isNotEmpty &&
      (_models.isNotEmpty || _modelInput.text.trim().isNotEmpty);
  late final List<Object> _initial;
  List<Object> get _values => [
    _name.text,
    _url.text,
    _key.text,
    _modelInput.text,
    _field.text,
    _timeout.text,
    _rpm.text,
    _enabled,
    for (final e in _models.entries) (e.key, e.value),
  ];
  bool get _dirty => !listEquals(_initial, _values);
  String t(String zh, String en) => tr(context, zh, en);

  @override
  void initState() {
    super.initState();
    final p = widget.old;
    _name.text = p?.name ?? '';
    _url.text = p?.baseUrl ?? '';
    _enabled = p?.enabled ?? true;
    if (p != null) {
      for (final id in p.models) {
        _models[id] = p.labels[id] ?? '';
      }
    }
    _field.text = p?.editField ?? 'image[]';
    _timeout.text = '${p?.timeoutSeconds ?? 300}';
    _rpm.text = '${p?.rpm ?? defaultProviderRpm}';
    _initial = _values;
  }

  @override
  void dispose() {
    for (final c in [_name, _url, _key, _modelInput, _field, _timeout, _rpm]) {
      c.dispose();
    }
    super.dispose();
  }

  void _change([VoidCallback? update]) => setState(() {
    _error = _modelError = _fetchMessage = null;
    update?.call();
  });

  Future<void> _back() async {
    if (_busy || _confirming) return;
    _confirming = true;
    try {
      if (!_dirty ||
          await _confirm(
            context,
            t('放弃更改？', 'Discard changes?'),
            t('未保存的编辑将丢失。', 'Unsaved edits will be lost.'),
            t('放弃', 'Discard'),
          )) {
        if (mounted) Navigator.pop(context);
      }
    } finally {
      _confirming = false;
    }
  }

  bool _addPending({bool fromSave = false}) {
    if (_busy) return false;
    final id = _modelId(_modelInput.text);
    final error = id == null
        ? t(
            '请输入有效的模型 ID：最多 120 个字符，不含空格。',
            'Enter a model ID of up to 120 characters without spaces.',
          )
        : _models.containsKey(id)
        ? t('这个模型已在列表中。', 'This model is already in the list.')
        : _models.length >= _limit
        ? t('最多可添加 30 个模型。', 'You can add up to 30 models.')
        : null;
    _change(() {
      if (id != null && error == null) {
        _models[id] = '';
        _modelInput.clear();
      } else if (fromSave) {
        _error = error;
      } else {
        _modelError = error;
      }
    });
    return error == null;
  }

  Future<void> _fetchModels() async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _change(() => _fetching = true);
    String failed(String code) =>
        '${providerMessage(context, code)} ${t('仍可手动添加模型。', 'You can still add models manually.')}';
    try {
      final result = await widget.service.probe(
        id: widget.old?.id,
        baseUrl: _url.text,
        apiKey: _key.text,
      );
      if (!mounted) return;
      if (result.code != 'probeListed') {
        setState(() => _fetchMessage = failed(result.code));
        return;
      }
      if (result.listedModels.isEmpty) {
        setState(
          () => _fetchMessage = t(
            '供应商未返回任何模型。可在下方手动添加模型 ID。',
            'The provider returned no models. Enter a model ID manually below.',
          ),
        );
        return;
      }
      final selected = await _pickDiscoveredModels(
        context,
        result.listedModels,
        _models.keys.toSet(),
      );
      if (!mounted) return;
      setState(() {
        var added = 0;
        final ids = selected ?? const <String>[];
        for (final id in ids) {
          if (_models.length == _limit) break;
          if (_modelId(id) != id || _models.containsKey(id)) continue;
          _models[id] = '';
          added++;
        }
        _fetchMessage = ids.isEmpty
            ? t('未添加新模型。', 'No new models added.')
            : added < ids.length
            ? t(
                '已添加 $added 个模型；其余 ID 无效、重复或超过上限。',
                'Added $added. Other IDs were invalid, duplicates or over the limit.',
              )
            : t('已添加 $added 个模型。', 'Models added: $added.');
      });
    } on GenerationFailure catch (e) {
      if (mounted) setState(() => _fetchMessage = failed(e.code));
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _write(Future<void> Function() action) async {
    if (_busy) return;
    _change(() => _writing = true);
    try {
      await action();
      if (mounted) Navigator.pop(context);
    } on GenerationFailure catch (e) {
      if (mounted) setState(() => _error = providerMessage(context, e.code));
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  Future<void> _save() async {
    if (!_canSave) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final rpm = int.tryParse(_rpm.text.trim());
    if (rpm == null || rpm < 1 || rpm > maxProviderRpm) {
      _change(() => _error = providerMessage(context, 'rpmSetting'));
      return;
    }
    if (_modelInput.text.isNotEmpty && !_addPending(fromSave: true)) return;
    await _write(() async {
      await widget.service.save(
        id: widget.old?.id,
        name: _name.text,
        baseUrl: _url.text,
        apiKey: _key.text,
        models: _models.keys.toList(),
        labels: Map.of(_models),
        enabled: _enabled,
        editField: _field.text,
        timeoutSeconds: int.tryParse(_timeout.text) ?? -1,
        rpm: rpm,
      );
    });
  }

  Future<void> _delete(ProviderConfig p) async {
    if (_busy) return;
    if (await _confirm(
          context,
          t('删除供应商？', 'Delete provider?'),
          t(
            '不会删除已有作品或对话。',
            'Existing images and conversations will not be deleted.',
          ),
          t('删除', 'Delete'),
        ) &&
        mounted) {
      await _write(() => widget.service.remove(p.id));
    }
  }

  Widget _caption(String text) => Text(
    text,
    style: Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );

  Widget _labeled(String label, Widget child, {String? help}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      child,
      if (help != null) ...[const SizedBox(height: 6), _caption(help)],
    ],
  );

  Widget _input(
    TextEditingController ctrl,
    String label, {
    String? id,
    String? hint,
    String? help,
    TextInputType? type,
    bool secret = false,
  }) => _labeled(
    label,
    Semantics(
      label: label,
      child: TextField(
        key: id == null ? null : ValueKey(id),
        controller: ctrl,
        enabled: !_busy,
        keyboardType: type,
        obscureText: secret && !_reveal,
        autocorrect: false,
        enableIMEPersonalizedLearning: !secret,
        enableSuggestions: !secret,
        onChanged: (_) => _change(() {
          if (secret && ctrl.text.isEmpty) _reveal = false;
        }),
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: id == 'provider-url'
              ? const Icon(Icons.dns_outlined, size: 20)
              : secret
              ? const Icon(Icons.key_outlined, size: 20)
              : null,
          suffixIcon: !secret
              ? null
              : IconButton(
                  tooltip: _reveal
                      ? t('隐藏新密钥', 'Hide new key')
                      : t('显示新密钥', 'Show new key'),
                  onPressed: _busy || _key.text.isEmpty
                      ? null
                      : () => setState(() => _reveal = !_reveal),
                  icon: Icon(
                    _reveal
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
        ),
      ),
    ),
    help: help,
  );

  Widget _modelSection() {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(t('模型列表', 'Models'), style: theme.textTheme.titleMedium),
                const SizedBox(width: 8),
                Text(
                  '${_models.length}/$_limit',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            OutlinedButton.icon(
              key: const ValueKey('provider-fetch-models'),
              onPressed: _busy || !_hasKey || _url.text.trim().isEmpty
                  ? null
                  : _fetchModels,
              icon: _fetching
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync, size: 18),
              label: Text(
                _fetching ? t('正在获取…', 'Fetching…') : t('获取模型', 'Fetch models'),
              ),
            ),
          ],
        ),
        if (_fetchMessage case final message?)
          Semantics(liveRegion: true, child: _caption(message)),
        const SizedBox(height: 12),
        if (_models.isEmpty)
          PaperPanel(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.image_outlined,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _caption(
                    t(
                      '尚未添加模型。从供应商获取，或在下方输入模型 ID。',
                      'No models added. Fetch models or enter a model ID below.',
                    ),
                  ),
                ),
              ],
            ),
          ),
        for (final entry in _models.entries)
          Padding(
            key: ValueKey('model-row-${entry.key}'),
            padding: const EdgeInsets.only(bottom: 6),
            child: _ModelRow(
              id: entry.key,
              label: entry.value,
              edit: _busy
                  ? null
                  : () async {
                      final value = await _editModelLabel(
                        context,
                        entry.key,
                        entry.value,
                      );
                      if (mounted && value != null) {
                        _change(() => _models[entry.key] = value);
                      }
                    },
              remove: _busy
                  ? null
                  : () => _change(() => _models.remove(entry.key)),
            ),
          ),
        const SizedBox(height: 12),
        _labeled(
          t('手动添加模型', 'Add a model manually'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('provider-model-input'),
                  controller: _modelInput,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => _change(),
                  onSubmitted: (_) => _addPending(),
                  decoration: InputDecoration(hintText: t('模型 ID', 'Model ID')),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                key: const ValueKey('provider-model-add'),
                tooltip: t('添加模型', 'Add model'),
                onPressed: _busy || _modelInput.text.trim().isEmpty
                    ? null
                    : _addPending,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        if (_modelError case final message?)
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.old;
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _back},
      child: PopScope(
        canPop: !_dirty && !_busy,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: _back),
            title: Text(
              old == null
                  ? t('新增供应商', 'Add provider')
                  : t('编辑供应商', 'Edit provider'),
            ),
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                        children: [
                          IrisEyebrow(t('连接设置', 'CONNECTION SETTINGS')),
                          const SizedBox(height: 16),
                          _input(
                            _name,
                            t('供应商名称', 'Provider name'),
                            id: 'provider-name',
                            hint: t('例如：我的图像服务', 'e.g. My image service'),
                          ),
                          const SizedBox(height: 16),
                          _labeled(
                            t('接口格式', 'API format'),
                            PaperPanel(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.layers_outlined,
                                    size: 20,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 10),
                                  const Expanded(child: Text('OpenAI Images')),
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: theme
                                          .colorScheme
                                          .surfaceContainerLowest,
                                      border: Border.all(
                                        color: theme.colorScheme.outlineVariant,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      child: Text(
                                        t('兼容', 'Compatible'),
                                        style: theme.textTheme.labelSmall,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _input(
                            _url,
                            'Base URL',
                            id: 'provider-url',
                            type: TextInputType.url,
                            hint: 'https://api.example.com/v1',
                            help: t(
                              'New API 请填含 /v1 的 HTTPS 基址，保留路径前缀。获取模型时自动拼接 /models，生成时拼接对应的 Images 端点。',
                              'For New API, include /v1 and any gateway prefix in your HTTPS base URL. Iris appends /models for discovery or the appropriate Images endpoint for generation.',
                            ),
                          ),
                          const SizedBox(height: 16),
                          _input(
                            _key,
                            t('API Key（必填）', 'API key (required)'),
                            id: 'provider-key',
                            secret: true,
                            hint: _retainKey
                                ? t('已保存 · 留空保留', 'Saved · leave blank to keep')
                                : t('输入 API Key', 'Enter API key'),
                            help: t(
                              '密钥仅保存在本机安全存储中。更换协议、域名或端口后需重新填写。',
                              'Keys are stored in secure storage on this device. A saved key is not carried over to a different origin.',
                            ),
                          ),
                          const SizedBox(height: 24),
                          _modelSection(),
                          const SizedBox(height: 16),
                          const Divider(),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(t('启用此供应商', 'Enable this provider')),
                            value: _enabled,
                            onChanged: _busy
                                ? null
                                : (v) => _change(() => _enabled = v),
                          ),
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text(t('高级设置', 'Advanced settings')),
                            children: [
                              _input(
                                _field,
                                t(
                                  '参考图 multipart 字段',
                                  'Reference multipart field',
                                ),
                              ),
                              const SizedBox(height: 12),
                              _input(
                                _timeout,
                                t('总超时（秒）', 'Total timeout (seconds)'),
                                type: TextInputType.number,
                              ),
                              const SizedBox(height: 12),
                              _input(
                                _rpm,
                                t('每分钟请求数（RPM）', 'Requests per minute (RPM)'),
                                type: TextInputType.number,
                                id: 'provider-rpm',
                                help: t(
                                  '每张图计 1 次，按该供应商最近 60 秒统计。默认 3（1–600）。',
                                  'Each image counts once in this provider’s last 60 seconds. Default: 3 (1–600).',
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                          ),
                          if (old != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: OutlinedButton.icon(
                                key: const ValueKey('provider-delete'),
                                onPressed: _busy ? null : () => _delete(old),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                  foregroundColor: theme.colorScheme.error,
                                  side: BorderSide(
                                    color: theme.colorScheme.error.withValues(
                                      alpha: .5,
                                    ),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 19,
                                ),
                                label: Text(t('删除供应商', 'Delete provider')),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Divider(),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error case final error?)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              error,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                        OverflowBar(
                          alignment: MainAxisAlignment.end,
                          spacing: 10,
                          overflowSpacing: 4,
                          children: [
                            OutlinedButton(
                              onPressed: _busy ? null : _back,
                              child: Text(t('取消', 'Cancel')),
                            ),
                            FilledButton(
                              key: const ValueKey('provider-save'),
                              onPressed: _canSave ? _save : null,
                              child: Text(t('保存供应商', 'Save provider')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
