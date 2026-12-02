import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/services/editor/exif_cleanup.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/image_render_pipeline.dart';

/// A JPEG that carries an EXIF preview picture, like a camera photo does.
Uint8List _jpegWithEmbeddedPreview() {
  final photo = img.Image(width: 64, height: 48);
  img.fill(photo, color: img.ColorRgb8(200, 30, 30));
  final preview = img.Image(width: 16, height: 12);
  img.fill(preview, color: img.ColorRgb8(200, 30, 30));

  photo.exif.imageIfd['Make'] = 'TestCam';
  photo.exif['ifd1']['ImageWidth'] = 16;
  photo.exif.thumbnailData = img.encodeJpg(preview);
  return img.encodeJpg(photo);
}

void main() {
  test('the test photo really carries a preview (control)', () {
    final decoded = img.decodeJpg(_jpegWithEmbeddedPreview())!;
    expect(decoded.exif.thumbnailData, isNotNull);
  });

  test('removeEmbeddedThumbnail drops the preview and keeps other EXIF', () {
    final decoded = img.decodeJpg(_jpegWithEmbeddedPreview())!;

    removeEmbeddedThumbnail(decoded);
    final reread = img.decodeJpg(img.encodeJpg(decoded))!;

    expect(reread.exif.thumbnailData, isNull);
    expect(reread.exif.imageIfd['Make']?.toString(), 'TestCam');
  });

  test('an edited copy saved by the pipeline has no old preview', () {
    const pipeline = ImageRenderPipeline();
    final decoded = pipeline.decode(_jpegWithEmbeddedPreview());

    final saved = pipeline.encode(decoded, RenderFormat.jpeg, 90);

    expect(img.decodeJpg(saved)!.exif.thumbnailData, isNull);
  });
}
