import 'package:flutter/foundation.dart';

/// A rendered preview as raw pixels: 4 bytes per pixel, in R, G, B, A order.
///
/// The editor's preview is handed to the screen in this form, so no time is
/// spent encoding a JPEG in Dart and then decoding it again to show it.
@immutable
class RenderedPixels {
  /// Pixel bytes, `width * height * 4` long.
  final Uint8List rgba;

  final int width;
  final int height;

  /// True for the quick, small draft shown right after a tap. The sharp
  /// picture follows unless a newer edit replaced it.
  final bool isDraft;

  const RenderedPixels({
    required this.rgba,
    required this.width,
    required this.height,
    this.isDraft = false,
  });

  /// Whether the byte count matches the size, so the bytes can be drawn.
  bool get isValid =>
      width > 0 && height > 0 && rgba.length == width * height * 4;
}
