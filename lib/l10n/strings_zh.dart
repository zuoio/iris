// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'strings.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class StringsZh extends Strings {
  StringsZh([String locale = 'zh']) : super(locale);

  @override
  String get studio => '创作';

  @override
  String get library => '作品';

  @override
  String get settings => '设置';

  @override
  String get appearance => '外观';

  @override
  String get language => '语言';

  @override
  String get system => '跟随系统';

  @override
  String get light => '浅色';

  @override
  String get dark => '深色';

  @override
  String get providers => '模型供应商';

  @override
  String get providersHint => '管理接口地址、密钥和模型';

  @override
  String get storage => '本机存储';

  @override
  String get clearCache => '清理缓存';

  @override
  String get privacy => '本机与隐私';

  @override
  String get privacyText =>
      '密钥在系统安全存储中。生成时，提示词和参考图会发送至你选择的供应商。作品和会话保存在本机，卸载可能丢失；主动导出的副本不受 Iris 管理。';

  @override
  String get cacheHint => '只移除可重建文件，不删除作品、草稿或密钥。';

  @override
  String get cacheDone => '缓存已清理';

  @override
  String get operationFailed => '操作失败，请重试或检查剩余空间。';

  @override
  String get retry => '重试';

  @override
  String get startupError => '无法打开本机数据。请检查可用空间并重试，原有数据不会被清除。';
}
