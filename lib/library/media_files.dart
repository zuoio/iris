part of 'library.dart';

class MediaValidationException extends MediaException {
  const MediaValidationException(super.zh, super.en);
}

MediaValidationException _tooLarge(int limit) => MediaValidationException(
  '图片超过 ${limit >> 20} MiB，请选择较小的图片。',
  'Image exceeds ${limit >> 20} MiB. Choose a smaller image.',
);

Future<void> _copyBounded(File source, File dest, int limit) async {
  if (await source.length() > limit) throw _tooLarge(limit);
  final copying = File('${dest.path}.copy');
  try {
    final writer = await copying.open(mode: FileMode.write);
    try {
      var total = 0;
      await for (final chunk in source.openRead()) {
        total += chunk.length;
        if (total > limit) throw _tooLarge(limit);
        await writer.writeFrom(chunk);
      }
      await writer.flush();
    } finally {
      await writer.close();
    }
    await copying.rename(dest.path);
  } finally {
    if (await copying.exists()) await copying.delete();
  }
}

class _Info {
  _Info(this.ext, this.width, this.height, this.preview);
  final String ext;
  final int width, height;
  final Uint8List? preview;
  MediaRecord get fields => {
    'width': width,
    'height': height,
    'mime': 'image/${ext == 'jpg' ? 'jpeg' : ext}',
  };
}

const _missingResult = MediaValidationException(
  '本地结果文件缺失，无法在本机重新保存。',
  'The local result is missing and cannot be saved again.',
);
const _unsupportedReference = MediaValidationException(
  '参考图仅支持 PNG、JPEG、WebP 或 GIF。',
  'References must be PNG, JPEG, WebP or GIF.',
);

Future<_Info> _inspect(
  File f,
  int limit, {
  bool thumbnail = false,
  bool reference = false,
}) async {
  if (await f.length() > limit) throw _tooLarge(limit);
  final handle = await f.open();
  late Uint8List header;
  try {
    header = await handle.read(256);
  } finally {
    await handle.close();
  }
  bool sig(List<int> bytes, [int offset = 0]) {
    if (header.length < bytes.length + offset) return false;
    for (var i = 0; i < bytes.length; i++) {
      if (header[i + offset] != bytes[i]) return false;
    }
    return true;
  }

  // ISO BMFF: only major/compatible brands inside the bounded ftyp box
  // count. Offset 12 is the minor version, not a brand.
  bool avif() {
    if (!sig('ftyp'.codeUnits, 4) || header.length < 16) return false;
    final end = math.min(
      ByteData.sublistView(header).getUint32(0),
      header.length,
    );
    for (var i = 8; i + 4 <= end; i += 4) {
      if (i != 12 && (sig('avif'.codeUnits, i) || sig('avis'.codeUnits, i))) {
        return true;
      }
    }
    return false;
  }

  final ext = sig([137, 80, 78, 71, 13, 10, 26, 10])
      ? 'png'
      : sig([255, 216, 255])
      ? 'jpg'
      : sig('GIF87a'.codeUnits) || sig('GIF89a'.codeUnits)
      ? 'gif'
      : sig('RIFF'.codeUnits) && sig('WEBP'.codeUnits, 8)
      ? 'webp'
      : avif()
      ? 'avif'
      : null;
  if (reference && (ext == null || ext == 'avif')) throw _unsupportedReference;
  if (ext == null) {
    throw const MediaValidationException(
      '图片无效，仅支持 PNG、JPEG、WebP、GIF 或 AVIF。',
      'Choose a valid PNG, JPEG, WebP, GIF or AVIF image.',
    );
  }
  final buffer = await ui.ImmutableBuffer.fromFilePath(f.path);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width, h = descriptor.height;
    if (!MediaLimits.acceptsDimensions(w, h)) {
      throw const MediaValidationException(
        '图片像素超限，请缩小图片再试。',
        'Image dimensions exceed the safety limit. Resize and try again.',
      );
    }
    // Decode a real frame, not just the header. A single serialized lane bounds
    // native decoder memory; never upscale a small image to make a thumbnail.
    final scale = math.min(1.0, (thumbnail ? 384 : 32) / math.max(w, h));
    codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (w * scale).round()),
      targetHeight: math.max(1, (h * scale).round()),
    );
    image = (await codec.getNextFrame()).image;
    final data = thumbnail
        ? await image.toByteData(format: ui.ImageByteFormat.png)
        : null;
    if (thumbnail && data == null) {
      throw StateError('Thumbnail encoding failed');
    }
    return _Info(
      ext,
      w,
      h,
      data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  } on MediaException {
    rethrow;
  } on Exception {
    throw const MediaValidationException(
      '图片无法解码，请更换文件。',
      'This image could not be decoded. Choose another file.',
    );
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
