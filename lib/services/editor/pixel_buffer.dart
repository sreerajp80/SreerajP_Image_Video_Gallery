import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The pixel buffer of [image] when it is plain 8-bit RGB or RGBA with no
/// palette, so a loop can change it directly; null for any other format.
///
/// Walking the buffer is many times faster than the `image` package's
/// per-pixel iterator, which costs several calls per pixel. Callers keep the
/// iterator as the fallback for every other format.
Uint8List? rawRgbBytes(img.Image image) {
  if (image.format != img.Format.uint8 || image.hasPalette) return null;
  if (image.numChannels != 3 && image.numChannels != 4) return null;
  final bytes = image.toUint8List();
  if (bytes.length != image.width * image.height * image.numChannels) {
    return null;
  }
  return bytes;
}
