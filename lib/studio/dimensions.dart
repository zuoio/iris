import 'dart:math' as math;

const studioRatios = ['1:1', '4:3', '3:2', '16:9', '9:16', '2:3', '3:4'];
const studioResolutions = ['1k', '2k', '4k'];
const studioQualities = ['auto', 'low', 'medium', 'high'];

/// Mirrors shared/constants.ts: fit the envelope before snapping either axis.
String studioSize(String ratio, String resolution) {
  final sides = ratio.split(':').map(int.parse).toList();
  final aspect = sides.first / sides.last;
  final long = switch (resolution) {
    '1k' => 1024.0,
    '2k' => 2048.0,
    '4k' => 3840.0,
    _ => throw ArgumentError.value(resolution),
  };
  final short = resolution == '4k' ? 2160.0 : long;
  final width = aspect >= 1
      ? math.min(long, short * aspect)
      : math.min(short, long * aspect);
  final height = aspect >= 1
      ? math.min(short, long / aspect)
      : math.min(long, short / aspect);
  int snap(double n) => math.max(256, (n / 16).round() * 16);
  return '${snap(width)}x${snap(height)}';
}
