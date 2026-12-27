import 'dart:math' as math;

const studioRatios = ['1:1', '4:3', '3:2', '16:9', '9:16', '2:3', '3:4'];
const studioResolutions = ['1k', '2k', '4k'];
const studioQualities = ['auto', 'low', 'medium', 'high'];

/// Mirrors shared/constants.ts: scale by the long edge before rounding.
String studioSize(String ratio, String resolution) {
  final sides = ratio.split(':').map(int.parse).toList();
  final longEdge = switch (resolution) {
    '1k' => 1024.0,
    '2k' => 2048.0,
    '4k' => 4096.0,
    _ => throw ArgumentError.value(resolution),
  };
  final scale = longEdge / math.max(sides.first, sides.last);
  int snap(int side) => math.max(256, (side * scale / 16).round() * 16);
  return '${snap(sides.first)}x${snap(sides.last)}';
}
