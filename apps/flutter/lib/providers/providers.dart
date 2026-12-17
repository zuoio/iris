import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show kReleaseMode, visibleForTesting, listEquals;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../core/lang.dart';
import '../core/identity.dart';
import '../core/media_limits.dart';
import '../core/store.dart';
import '../settings/directory.dart';

part 'configuration.dart';
part 'images.dart';
part 'diagnostics.dart';
part 'page.dart';
part 'editor.dart';
part 'model_row.dart';
part 'model_catalog.dart';

/// Codes are safe for persistence and localization. Diagnostics are memory-only and excluded from logs.
class GenerationFailure implements Exception {
  const GenerationFailure(
    this.code, {
    this.uncertain = false,
    this.download,
    this.diagnostic,
  });
  final ProviderDiagnostic? diagnostic;
  GenerationFailure withDiagnostic(ProviderDiagnostic value) =>
      GenerationFailure(
        code,
        uncertain: uncertain,
        download: download,
        diagnostic: value,
      );
  final String code;
  final bool uncertain;
  final DownloadRetry? download;
  @override
  String toString() => 'GenerationFailure($code)';
}

/// Opaque and intentionally memory-only: a signed URL can be a credential.
class DownloadRetry {
  const DownloadRetry._(this._uri, this._timeout);
  final Uri _uri;
  final int _timeout;
}

String _token() =>
    base64Url.encode(List.generate(18, (_) => _random.nextInt(256)));
final _random = Random.secure();

const defaultProviderRpm = 3;
const maxProviderRpm = 600;
const providerDispatchBucket = 'providerDispatches';

int _storedRpm(Object? raw) =>
    raw is int && raw >= 1 && raw <= maxProviderRpm ? raw : defaultProviderRpm;

class ProviderConfig {
  ProviderConfig._(Map<String, dynamic> row)
    : id = row['id'] as String,
      name = row['name'] as String,
      baseUrl = row['baseUrl'] as String,
      enabled = row['enabled'] as bool,
      models = List<String>.unmodifiable(row['models'] as List),
      labels = Map<String, String>.unmodifiable(
        Map<String, String>.from(row['labels'] ?? {}),
      ),
      editField = row['editField'] as String? ?? 'image[]',
      timeoutSeconds = row['timeoutSeconds'] as int? ?? 300,
      rpm = _storedRpm(row['rpm']),
      _keyRef = row['keyRef'] as String?;
  final String id, name, baseUrl, editField;
  final bool enabled;
  final List<String> models;
  final Map<String, String> labels;
  final int timeoutSeconds, rpm;
  final String? _keyRef;
  bool get hasApiKey => _keyRef != null;
  String labelFor(String id) => labels[id] ?? id;
}

class ProbeResult {
  const ProbeResult(this.code, {this.listedModels = const []});
  final String code;
  final List<String> listedModels;
}
