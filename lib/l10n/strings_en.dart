// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'strings.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class StringsEn extends Strings {
  StringsEn([String locale = 'en']) : super(locale);

  @override
  String get studio => 'Studio';

  @override
  String get library => 'Library';

  @override
  String get settings => 'Settings';

  @override
  String get appearance => 'Appearance';

  @override
  String get language => 'Language';

  @override
  String get system => 'System default';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get providers => 'Model providers';

  @override
  String get providersHint => 'Manage endpoints, keys and models';

  @override
  String get storage => 'On this device';

  @override
  String get clearCache => 'Clear cache';

  @override
  String get privacy => 'Privacy on this device';

  @override
  String get privacyText =>
      'Keys are kept in secure storage. Generation sends your prompt and references to the selected provider. Your work and conversations stay on this device and may be lost on uninstall. Exported copies are managed outside Iris.';

  @override
  String get cacheHint =>
      'Removes rebuildable files, not artwork, drafts or keys.';

  @override
  String get cacheDone => 'Cache cleared';

  @override
  String get operationFailed =>
      'Something went wrong. Check available storage and try again.';

  @override
  String get retry => 'Retry';

  @override
  String get startupError =>
      'Local data could not be opened. Check available space and try again. Your data has not been reset.';
}
