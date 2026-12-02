import 'dart:io';
import 'dart:typed_data';

// An actual generated, opaque RGB PNG. No network, real prompts or fixtures.
Uint8List png({int width = 80, int height = 40}) {
  List<int> word(int x) => [
    x >>> 24,
    (x >>> 16) & 255,
    (x >>> 8) & 255,
    x & 255,
  ];
  List<int> chunk(String type, List<int> payload) {
    final content = [...type.codeUnits, ...payload];
    var crc = 0xffffffff;
    for (final b in content) {
      crc ^= b;
      for (var j = 0; j < 8; j++) {
        crc = crc & 1 == 1 ? 0xedb88320 ^ (crc >>> 1) : crc >>> 1;
      }
    }
    return [...word(payload.length), ...content, ...word(crc ^ 0xffffffff)];
  }

  return Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ...chunk('IHDR', [...word(width), ...word(height), 8, 2, 0, 0, 0]),
    ...chunk(
      'IDAT',
      zlib.encode([
        for (var y = 0; y < height; y++) ...[
          0,
          for (var x = 0; x < width; x++) ...[x & 255, y & 255, 60],
        ],
      ]),
    ),
    ...chunk('IEND', []),
  ]);
}
