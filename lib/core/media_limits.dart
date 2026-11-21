/// Limits apply consistently to network responses, staged files and import.
abstract final class MediaLimits {
  static const resultBytes = 32 * 1024 * 1024;
  static const referenceBytes = 20 * 1024 * 1024;
  static const maxPixels = 24 * 1024 * 1024;
  static const maxEdge = 16384;
  static bool acceptsDimensions(int w, int h) =>
      w > 0 && h > 0 && w <= maxEdge && h <= maxEdge && w * h <= maxPixels;
}
