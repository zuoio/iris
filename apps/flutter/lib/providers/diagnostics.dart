part of 'providers.dart';

/// Only a bounded, redacted preview travels to the UI, never to the store.
class ProviderDiagnostic {
  const ProviderDiagnostic(this.status, this.text, {this.truncated = false});
  final int? status;
  final String text;
  final bool truncated;
}

const _previewLimit = 4096;
final _privateField = RegExp(
  r'authorization|api[-_]?key|token|password|secret|cookie|signature|b64_json|^prompt$|^url$',
  caseSensitive: false,
);

String _redact(String text, String key) {
  final token = key
      .replaceFirst(RegExp(r'^bearer\s+', caseSensitive: false), '')
      .trim();
  if (token.isNotEmpty) text = text.replaceAll(token, '[…]');
  return text
      .replaceAll(
        RegExp(r'''https?://[^\s"'<>]+''', caseSensitive: false),
        '[URL]',
      )
      .replaceAll(
        RegExp(r'''\bBearer\s+[^\s"',}]+''', caseSensitive: false),
        'Bearer […]',
      )
      .replaceAllMapped(
        RegExp(
          r'''([\w-]*(?:api[-_]?key|token|password|secret|cookie|signature|authorization|b64_json)[\w-]*["']?\s*[:=]\s*)(?:"[^"\n]*(?:"|$)|'[^'\n]*(?:'|$)|[^\r\n,}]+)''',
          caseSensitive: false,
        ),
        (m) => '${m[1]}"[…]"',
      );
}

ProviderDiagnostic _preview(
  int status,
  List<int> data,
  String key, {
  bool cut = false,
}) {
  final truncated = cut || data.length > _previewLimit;
  var text = utf8.decode(
    data.take(_previewLimit).toList(),
    allowMalformed: true,
  );
  if (truncated) {
    // Do not display a credential or URL fragment split at the byte boundary.
    text = text.replaceFirst(RegExp(r'''[^\s"',{}]*$'''), '');
  }
  Object? scrub(Object? value, int depth) => depth > 20
      ? '[…]'
      : switch (value) {
          Map() => {
            for (final e in value.entries)
              _redact(
                e.key as String,
                key,
              ): _privateField.hasMatch(e.key as String)
                  ? '[…]'
                  : scrub(e.value, depth + 1),
          },
          List() => value.map((entry) => scrub(entry, depth + 1)).toList(),
          String() => _redact(value, key),
          _ => value,
        };
  try {
    text = const JsonEncoder.withIndent('  ')
        .convert(scrub(jsonDecode(text), 0));
  } on FormatException {
    text = _redact(text, key);
  }
  return ProviderDiagnostic(
    status,
    text.substring(0, min(text.length, _previewLimit)).trim(),
    truncated: truncated || text.length > _previewLimit,
  );
}

Future<ProviderDiagnostic> _errorResponse(
  HttpClientResponse response, [
  String key = '',
]) async {
  final bytes = BytesBuilder();
  try {
    await for (final chunk in response) {
      final room = _previewLimit + 1 - bytes.length;
      bytes.add(chunk.length <= room ? chunk : chunk.sublist(0, room));
      if (bytes.length > _previewLimit) break;
    }
  } on IOException {
    return _preview(response.statusCode, bytes.takeBytes(), key, cut: true);
  }
  return _preview(response.statusCode, bytes.takeBytes(), key);
}

String _transportDetail(Object error) => switch (error) {
  SocketException(:final osError?) =>
    'SocketException: ${osError.message} (${osError.errorCode})',
  TlsException(:final osError?) =>
    'TLS: ${osError.message} (${osError.errorCode})',
  HttpException(:final message) => _redact(message, ''),
  _ => error.runtimeType.toString(),
};
