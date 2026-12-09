part of 'page.dart';

const _replyCorners = BorderRadius.all(Radius.circular(14));
const _replyActionExtent = 44.0;
const _replyActionRailWidth = _replyActionExtent + 4;
const _replyActionInset = 2.0;
const _replyActionSpacing = 6.0;
const _replyActionCount = 4;

({Size imageSize, Size cardSize, bool actionsBeside}) _replyImageLayout(
  double width,
  double aspect,
  double windowHeight,
) {
  var imageWidth = width, actionsBeside = false;
  if (aspect < 1) {
    // Use window height so opening the keyboard doesn't resize artwork.
    final heightCap = (windowHeight * .46).clamp(160.0, 400.0);
    final sideWidth = (width - _replyActionRailWidth).clamp(
      0.0,
      heightCap * aspect,
    );
    actionsBeside =
        sideWidth / aspect >=
        _replyActionCount * _replyActionExtent + 2 * _replyActionInset;
    imageWidth = actionsBeside
        ? sideWidth
        : width.clamp(0.0, heightCap * aspect);
  }
  final image = Size(imageWidth, imageWidth / aspect);
  if (actionsBeside) {
    return (
      imageSize: image,
      cardSize: Size(image.width + _replyActionRailWidth, image.height),
      actionsBeside: true,
    );
  }

  // Match the footer Wrap even when a very narrow viewport needs more rows.
  final perRow =
      ((width + _replyActionSpacing) ~/
              (_replyActionExtent + _replyActionSpacing))
          .clamp(1, _replyActionCount);
  final rows = (_replyActionCount + perRow - 1) ~/ perRow;
  final footerHeight = rows * _replyActionExtent + 2 * _replyActionInset;
  return (
    imageSize: image,
    cardSize: Size(width, image.height + footerHeight),
    actionsBeside: false,
  );
}

double? _artAspect(StudioRow image) {
  final w = image['width'], h = image['height'];
  return w is num && h is num && w > 0 && h > 0 ? w / h : null;
}

({double aspect, String caption}) _requestedReplyImage(StudioRow batch) {
  final ratio = batch['ratio'];
  final pixels = RegExp(r'^(\d+)x(\d+)$').firstMatch('${batch['size']}');
  final sides =
      (pixels == null ? '$ratio'.split(':') : [pixels[1]!, pixels[2]!])
          .map(int.tryParse)
          .toList();
  final aspect = sides.length == 2 && (sides[0] ?? 0) > 0 && (sides[1] ?? 0) > 0
      ? sides[0]! / sides[1]!
      : 1.0;
  return (
    aspect: aspect,
    caption: [
      if (ratio is String && ratio.isNotEmpty) ratio,
      if (pixels != null) '${pixels[1]} × ${pixels[2]}',
    ].join(' · '),
  );
}
