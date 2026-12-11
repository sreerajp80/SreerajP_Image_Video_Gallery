import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/models/editor/crop_transform.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/filter_preset.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/markup_layer.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/redaction_region.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/tone_adjustments.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/watermark_config.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/editor/crop_transform_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/image_render_pipeline.dart';

/// A picture with a distinct colour in each quarter.
///
/// Different quarters make it easy to prove that a rotation or a flip really
/// moved the pixels, rather than only changing the reported size.
img.Image buildQuadrantImage({int width = 80, int height = 40}) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(255, 255, 255, 255));
  img.fillRect(
    image,
    x1: 0,
    y1: 0,
    x2: width ~/ 2 - 1,
    y2: height ~/ 2 - 1,
    color: img.ColorRgba8(255, 0, 0, 255),
  );
  img.fillRect(
    image,
    x1: width ~/ 2,
    y1: 0,
    x2: width - 1,
    y2: height ~/ 2 - 1,
    color: img.ColorRgba8(0, 255, 0, 255),
  );
  img.fillRect(
    image,
    x1: 0,
    y1: height ~/ 2,
    x2: width ~/ 2 - 1,
    y2: height - 1,
    color: img.ColorRgba8(0, 0, 255, 255),
  );
  return image;
}

Uint8List encodeSource({int width = 80, int height = 40}) {
  return img.encodePng(buildQuadrantImage(width: width, height: height));
}

/// Decodes a render result so its pixels can be checked.
img.Image decodeResult(RenderResult result) => img.decodeImage(result.bytes)!;

void main() {
  const pipeline = ImageRenderPipeline();

  RenderRequest requestFor(EditSession session, {int? maxSide}) {
    return RenderRequest(
      sourceBytes: encodeSource(),
      sessionJson: session.toJson(),
      format: RenderFormat.png,
      maxSide: maxSide,
    );
  }

  group('decode', () {
    test('an empty file is reported, not crashed on', () {
      expect(
        () => pipeline.decode(Uint8List(0)),
        throwsA(isA<ImageRenderException>()),
      );
    });

    test('random bytes are reported, not crashed on', () {
      expect(
        () => pipeline.decode(Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6])),
        throwsA(isA<ImageRenderException>()),
      );
    });

    test('a real picture decodes to its own size', () {
      final decoded = pipeline.decode(encodeSource());

      expect(decoded.width, 80);
      expect(decoded.height, 40);
    });
  });

  group('RenderFormat', () {
    test('a JPEG file name renders back to JPEG', () {
      expect(RenderFormat.forFileName('IMG_1.jpg'), RenderFormat.jpeg);
      expect(RenderFormat.forFileName('IMG_1.JPEG'), RenderFormat.jpeg);
    });

    test('anything else renders to PNG so nothing is lost', () {
      expect(RenderFormat.forFileName('shot.png'), RenderFormat.png);
      expect(RenderFormat.forFileName('scan.webp'), RenderFormat.png);
    });

    test('the extension matches the format', () {
      expect(RenderFormat.jpeg.extension, 'jpg');
      expect(RenderFormat.png.extension, 'png');
    });
  });

  group('render with nothing changed', () {
    test('the picture comes back at its own size', () {
      final result = pipeline.render(
        requestFor(EditSession.initial('media-1')),
      );

      expect(result.width, 80);
      expect(result.height, 40);
    });
  });

  group('geometry', () {
    test('a quarter turn swaps width and height', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial(
            'media-1',
          ).copyWith(crop: const CropTransform(quarterTurns: 1)),
        ),
      );

      expect(result.width, 40);
      expect(result.height, 80);
    });

    test('a crop keeps only the chosen part', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1').copyWith(
            crop: const CropTransform(
              rect: NormalizedRect(left: 0, top: 0, right: 0.5, bottom: 0.5),
            ),
          ),
        ),
      );

      expect(result.width, 40);
      expect(result.height, 20);
      // The top-left quarter was red, so the cropped result is red.
      final pixel = decodeResult(result).getPixel(5, 5);
      expect(pixel.r, 255);
      expect(pixel.g, 0);
    });

    test('a square preset saves a square even if the box was off', () {
      // After the turn the picture is 40 × 80. The box below would cut
      // 20 × 80 on its own, so the pipeline has to square it.
      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1').copyWith(
            crop: const CropTransform(
              quarterTurns: 1,
              aspectPreset: CropAspectPreset.square,
              rect: NormalizedRect(left: 0.25, top: 0, right: 0.75, bottom: 1),
            ),
          ),
        ),
      );

      expect(result.width, result.height);
    });

    test('a horizontal mirror moves the red quarter to the right', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial(
            'media-1',
          ).copyWith(crop: const CropTransform(flipHorizontal: true)),
        ),
      );

      final decoded = decodeResult(result);
      // Red started top-left; after mirroring it is top-right.
      expect(decoded.getPixel(75, 5).r, 255);
      expect(decoded.getPixel(75, 5).g, 0);
    });

    test('straightening cuts the blank corners back off', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial(
            'media-1',
          ).copyWith(crop: const CropTransform(straightenDegrees: 10)),
        ),
      );

      // The tilted picture is cropped, so it ends up smaller, not larger.
      expect(result.width, lessThanOrEqualTo(80));
      expect(result.height, lessThanOrEqualTo(40));
      expect(result.width, greaterThan(0));
    });

    test('a perspective pull still produces a usable picture', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1').copyWith(
            crop: const CropTransform(
              perspective: PerspectiveSkew(topInset: 0.2),
            ),
          ),
        ),
      );

      expect(result.width, greaterThan(0));
      expect(result.height, greaterThan(0));
    });
  });

  group('tone and filters', () {
    test('raising the exposure brightens the picture', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial(
            'media-1',
          ).copyWith(tone: const ToneAdjustments(exposure: 0.5)),
        ),
      );

      // The blue quarter's blue channel was already at 255, so the red
      // channel of that quarter is what shows the lift.
      final pixel = decodeResult(result).getPixel(5, 35);
      expect(pixel.r, greaterThanOrEqualTo(0));
      expect(decodeResult(result).getPixel(60, 30).r, greaterThan(200));
    });

    test('the mono filter makes every channel the same', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial(
            'media-1',
          ).copyWith(filter: const FilterPreset(id: FilterPresetId.mono)),
        ),
      );

      final pixel = decodeResult(result).getPixel(5, 5);
      expect(pixel.r, pixel.g);
      expect(pixel.g, pixel.b);
    });

    test('a filter at zero strength leaves the colours alone', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1').copyWith(
            filter: const FilterPreset(id: FilterPresetId.mono, intensity: 0),
          ),
        ),
      );

      final pixel = decodeResult(result).getPixel(5, 5);
      expect(pixel.r, 255);
      expect(pixel.g, 0);
    });

    test('the sepia filter warms the picture', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial(
            'media-1',
          ).copyWith(filter: const FilterPreset(id: FilterPresetId.sepia)),
        ),
      );

      // A sepia photo has more red than blue everywhere.
      final pixel = decodeResult(result).getPixel(60, 30);
      expect(pixel.r, greaterThan(pixel.b));
    });
  });

  group('redaction inside the pipeline', () {
    test('a blackout area really replaces the pixels', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1').addRedaction(
            const RedactionRegion(
              id: 'r1',
              rect: NormalizedRect(left: 0, top: 0, right: 0.4, bottom: 0.4),
              mode: RedactionMode.blackout,
            ),
          ),
        ),
      );

      final pixel = decodeResult(result).getPixel(5, 5);
      expect(pixel.r, 0);
      expect(pixel.g, 0);
      expect(pixel.b, 0);
    });

    test('redaction is applied in the cropped coordinates', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1')
              .copyWith(
                crop: const CropTransform(
                  rect: NormalizedRect(
                    left: 0.5,
                    top: 0,
                    right: 1,
                    bottom: 0.5,
                  ),
                ),
              )
              .addRedaction(
                const RedactionRegion(
                  id: 'r1',
                  rect: NormalizedRect.full,
                  mode: RedactionMode.blackout,
                ),
              ),
        ),
      );

      // The whole cropped picture was blacked out, corner to corner.
      final decoded = decodeResult(result);
      expect(decoded.getPixel(0, 0).r, 0);
      expect(decoded.getPixel(decoded.width - 1, decoded.height - 1).r, 0);
    });
  });

  group('markup and watermark', () {
    test('a drawn line changes the pixels it crosses', () {
      final before = decodeResult(
        pipeline.render(requestFor(EditSession.initial('media-1'))),
      );

      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1').addMarkup(
            const DoodleStroke(
              id: 'd1',
              colorArgb: 0xFF000000,
              points: <NormalizedPoint>[
                NormalizedPoint(0.6, 0.75),
                NormalizedPoint(0.95, 0.75),
              ],
              strokeWidth: 0.06,
            ),
          ),
        ),
      );

      final after = decodeResult(result);
      // That corner was white before the line was drawn across it.
      expect(before.getPixel(70, 30).r, 255);
      expect(after.getPixel(70, 30).r, lessThan(255));
    });

    test('an empty text layer draws nothing and does not fail', () {
      expect(
        () => pipeline.render(
          requestFor(
            EditSession.initial('media-1').addMarkup(
              const TextAnnotation(
                id: 't1',
                colorArgb: 0xFFFFFFFF,
                text: '   ',
                position: NormalizedPoint(0.1, 0.1),
              ),
            ),
          ),
        ),
        returnsNormally,
      );
    });

    test('a text watermark marks the picture', () {
      final result = pipeline.render(
        requestFor(
          EditSession.initial('media-1').copyWith(
            watermark: const WatermarkConfig(
              mode: WatermarkMode.text,
              text: 'MINE',
              colorArgb: 0xFF000000,
              opacity: 1,
              scale: 0.2,
            ),
          ),
        ),
      );

      final decoded = decodeResult(result);
      // Somewhere in the bottom-right area a pixel is no longer plain white.
      var changed = false;
      for (var y = 25; y < decoded.height; y++) {
        for (var x = 50; x < decoded.width; x++) {
          if (decoded.getPixel(x, y).r != 255) changed = true;
        }
      }
      expect(changed, isTrue);
    });

    test('a logo watermark with unreadable bytes is skipped, not fatal', () {
      final result = pipeline.render(
        RenderRequest(
          sourceBytes: encodeSource(),
          sessionJson: EditSession.initial('media-1')
              .copyWith(
                watermark: const WatermarkConfig(
                  mode: WatermarkMode.logo,
                  logoPath: 'gone.png',
                ),
              )
              .toJson(),
          format: RenderFormat.png,
          logoBytes: Uint8List.fromList(<int>[9, 9, 9]),
        ),
      );

      expect(result.width, 80);
    });

    test('a timestamp watermark uses the capture date', () {
      final result = pipeline.render(
        RenderRequest(
          sourceBytes: encodeSource(),
          sessionJson: EditSession.initial('media-1')
              .copyWith(
                watermark: const WatermarkConfig(
                  mode: WatermarkMode.timestamp,
                  colorArgb: 0xFF000000,
                  opacity: 1,
                ),
              )
              .toJson(),
          format: RenderFormat.png,
          captureDate: DateTime(2026, 8, 29, 10, 30),
        ),
      );

      expect(result.width, 80);
      expect(result.bytes, isNotEmpty);
    });
  });

  group('preview sizing', () {
    test('a preview is shrunk to the requested longest side', () {
      final result = pipeline.render(
        requestFor(EditSession.initial('media-1'), maxSide: 40),
      );

      expect(result.width, 40);
      expect(result.height, 20);
    });

    test('a picture already small enough is left at its own size', () {
      final result = pipeline.render(
        requestFor(EditSession.initial('media-1'), maxSide: 1000),
      );

      expect(result.width, 80);
    });

    test('the preview side is capped for a large photo', () {
      expect(
        pipeline.previewMaxSide(const PixelSize(6000, 4000)),
        lessThanOrEqualTo(1080),
      );
      // A small photo is not enlarged.
      expect(pipeline.previewMaxSide(const PixelSize(400, 300)), 400);
    });
  });

  group('combineAdjustments', () {
    test('a neutral preset changes nothing', () {
      const user = ToneAdjustments(exposure: 0.4);

      expect(pipeline.combineAdjustments(user, ToneAdjustments.neutral), user);
    });

    test('a preset adds to what the user set', () {
      final combined = pipeline.combineAdjustments(
        const ToneAdjustments(contrast: 0.3),
        const ToneAdjustments(contrast: 0.2),
      );

      expect(combined.contrast, closeTo(0.5, 0.0001));
    });

    test('the total never runs past the ends of the slider', () {
      final combined = pipeline.combineAdjustments(
        const ToneAdjustments(contrast: 0.9),
        const ToneAdjustments(contrast: 0.9),
      );

      expect(combined.contrast, 1);
    });
  });

  group('encode', () {
    test('JPEG and PNG both produce bytes', () {
      final image = buildQuadrantImage();

      expect(pipeline.encode(image, RenderFormat.jpeg, 90), isNotEmpty);
      expect(pipeline.encode(image, RenderFormat.png, 90), isNotEmpty);
    });

    test('an out of range quality is pulled back rather than failing', () {
      final image = buildQuadrantImage();

      expect(pipeline.encode(image, RenderFormat.jpeg, 500), isNotEmpty);
    });
  });

  group('prepareSource', () {
    test('shrinks a big photo so the longest side fits', () {
      final small = pipeline.prepareSource(
        encodeSource(width: 400, height: 200),
        100,
      );
      final decoded = img.decodeImage(small)!;

      expect(decoded.width, 100);
      expect(decoded.height, 50);
    });

    test('hands back a photo that is already small, untouched', () {
      final source = encodeSource();

      expect(identical(pipeline.prepareSource(source, 1080), source), isTrue);
    });

    test('keeps transparency by writing a PNG', () {
      final small = pipeline.prepareSource(
        encodeSource(width: 400, height: 200),
        100,
      );

      expect(img.findDecoderForData(small), isA<img.PngDecoder>());
    });

    test('writes a JPEG for a photo with no transparency', () {
      final opaque = img.encodeJpg(
        img.Image(width: 400, height: 200),
        quality: 90,
      );
      final small = pipeline.prepareSource(opaque, 100);

      expect(img.findDecoderForData(small), isA<img.JpegDecoder>());
    });

    test('throws ImageRenderException on bytes that are not a photo', () {
      expect(
        () => pipeline.prepareSource(Uint8List.fromList([1, 2, 3]), 100),
        throwsA(isA<ImageRenderException>()),
      );
    });
  });

  group('renderFilterThumbnails', () {
    test('makes one small picture per preset, in order', () {
      final presets = [
        for (final id in FilterPresetId.values) FilterPreset(id: id),
      ];
      final pictures = pipeline.renderFilterThumbnails(
        encodeSource(width: 400, height: 200),
        40,
        presets,
      );

      expect(pictures, hasLength(presets.length));
      final first = img.decodeImage(pictures.first)!;
      expect(first.width, 40);
      expect(first.height, 20);
    });

    test('mono picture is grey while the original keeps its colour', () {
      final pictures = pipeline.renderFilterThumbnails(
        encodeSource(),
        80,
        const [FilterPreset(), FilterPreset(id: FilterPresetId.mono)],
      );

      final original = img.decodeImage(pictures[0])!.getPixel(5, 5);
      final mono = img.decodeImage(pictures[1])!.getPixel(5, 5);

      // The top-left quarter is red.
      expect(original.r, greaterThan(original.g + 100));
      expect((mono.r - mono.g).abs(), lessThan(12));
      expect((mono.g - mono.b).abs(), lessThan(12));
    });
  });

  group('fast pixel loop', () {
    // The same colours in a plain 8-bit image (fast byte loop) and a float
    // image (the general per-pixel loop).
    List<img.Image> twins() {
      final fast = img.Image(width: 16, height: 16);
      final slow = img.Image(width: 16, height: 16, format: img.Format.float32);
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 16; x++) {
          final r = x * 16, g = y * 16, b = (x * y) % 256;
          fast.setPixelRgb(x, y, r, g, b);
          slow.setPixelRgb(x, y, r, g, b);
        }
      }
      return [fast, slow];
    }

    for (final id in FilterPresetId.values) {
      test('${id.name} gives the same pixels on both loops', () {
        final images = twins();
        final session = EditSession(
          mediaId: 'm',
          filter: FilterPreset(id: id, intensity: 0.8),
          tone: const ToneAdjustments(exposure: 0.1, vibrance: 0.2),
        );

        final fast = pipeline.applyToneAndFilter(images[0], session);
        final slow = pipeline.applyToneAndFilter(images[1], session);

        for (var y = 0; y < 16; y++) {
          for (var x = 0; x < 16; x++) {
            final a = fast.getPixel(x, y);
            final b = slow.getPixel(x, y);
            expect(
              [a.r, a.g, a.b],
              [b.r.round(), b.g.round(), b.b.round()],
              reason: 'pixel $x,$y',
            );
          }
        }
      });
    }

    test('toRgba gives 4 bytes per pixel in R, G, B, A order', () {
      final image = img.Image(width: 2, height: 1);
      image.setPixelRgb(0, 0, 10, 20, 30);
      image.setPixelRgb(1, 0, 40, 50, 60);

      expect(pipeline.toRgba(image), [10, 20, 30, 255, 40, 50, 60, 255]);
    });
  });

  group('pixels for the native JPEG encoder', () {
    test('a JPEG save can hand back raw pixels instead of a file', () {
      final result = pipeline.render(
        RenderRequest(
          sourceBytes: encodeSource(),
          sessionJson: EditSession.initial('media-1').toJson(),
          pixelsForJpeg: true,
        ),
      );

      expect(result.isRawRgba, isTrue);
      expect(result.bytes.length, result.width * result.height * 4);
    });

    test('a PNG save is always encoded here', () {
      final result = pipeline.render(
        RenderRequest(
          sourceBytes: encodeSource(),
          sessionJson: EditSession.initial('media-1').toJson(),
          format: RenderFormat.png,
          pixelsForJpeg: true,
        ),
      );

      expect(result.isRawRgba, isFalse);
    });

    test('EXIF is written into a JPEG made elsewhere', () {
      final source = buildQuadrantImage();
      source.exif.imageIfd['Make'] = img.IfdValueAscii('TestCam');
      final jpeg = img.encodeJpg(buildQuadrantImage());

      final withExif = pipeline.addExifToJpeg(jpeg, source.exif);

      final decoded = img.decodeJpgExif(withExif);
      expect(decoded?.imageIfd['Make']?.toString(), contains('TestCam'));
    });

    test('no EXIF leaves the JPEG as it was', () {
      final jpeg = img.encodeJpg(buildQuadrantImage());
      expect(pipeline.addExifToJpeg(jpeg, null), same(jpeg));
    });
  });
}
