import 'package:image/image.dart' as img;

/// Removes the small preview picture stored inside a photo's EXIF data.
///
/// A camera JPEG carries a tiny copy of itself in EXIF ("IFD1", about
/// 160 × 120). The `image` package keeps that EXIF when it decodes, and
/// `encodeJpg` writes it back. So an edited or converted copy would carry
/// the *original's* little preview. On Android 10 the system's thumbnail
/// maker uses that preview for JPEGs, and the gallery grid then shows the
/// original colours instead of the edit.
///
/// Only the preview goes; the rest of the EXIF (date, camera, GPS) stays
/// exactly as the caller left it. Orientation needs no change here: the
/// decoder already turns the pixels upright and clears that tag.
void removeEmbeddedThumbnail(img.Image image) {
  final exif = image.exif;
  exif.thumbnailData = null;
  exif.directories.remove('ifd1');
}
