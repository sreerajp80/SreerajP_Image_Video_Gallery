import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/crop_transform.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/filter_preset.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/tone_adjustments.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/watermark_config.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/editor/crop_transform_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/exif_cleanup.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/filter_preset_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/hsl_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/pixel_buffer.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/markup_render_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/redaction_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/selective_mask_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/tone_adjustment_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/watermark_service.dart';
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';

/// The file type the render writes out.
enum RenderFormat {
  jpeg,
  png;

  /// The extension this format uses, without the dot.
  String get extension => this == RenderFormat.jpeg ? 'jpg' : 'png';

  /// The format that suits a file called [fileName].
  ///
  /// Anything that is not clearly a JPEG becomes a PNG, because PNG keeps
  /// transparency and never loses quality a second time.
  static RenderFormat forFileName(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return RenderFormat.jpeg;
    }
    return RenderFormat.png;
  }
}

/// Everything one render needs, in a shape that can cross into an isolate.
///
/// Only plain values are carried: bytes, a JSON session, and numbers. Service
/// objects stay on this side of the boundary.
@immutable
class RenderRequest {
  /// Bytes of the original photo.
  final Uint8List sourceBytes;

  /// The edit, as JSON, so nothing but data crosses the isolate boundary.
  final String sessionJson;

  /// Longest side of the result, or null to keep the full resolution.
  final int? maxSide;

  /// The file type to encode.
  final RenderFormat format;

  /// JPEG quality, 0 to 100. Ignored for PNG.
  final int quality;

  /// Bytes of the watermark logo, or null when there is no logo.
  final Uint8List? logoBytes;

  /// The photo's capture date, used by the timestamp watermark.
  final DateTime? captureDate;

  /// For a JPEG: hand back raw RGBA pixels and the EXIF to keep, instead of
  /// encoding here. Android's own JPEG encoder is many times faster than
  /// the Dart one, so the save asks for this and encodes natively.
  final bool pixelsForJpeg;

  const RenderRequest({
    required this.sourceBytes,
    required this.sessionJson,
    this.maxSide,
    this.format = RenderFormat.jpeg,
    this.quality = AppConstants.editorJpegQuality,
    this.logoBytes,
    this.captureDate,
    this.pixelsForJpeg = false,
  });
}

/// What a render produced.
@immutable
class RenderResult {
  /// The finished image, encoded and ready to write; or, when [isRawRgba],
  /// straight RGBA pixels, four bytes each, row by row.
  final Uint8List bytes;

  final int width;
  final int height;

  /// Whether [bytes] are raw pixels still to be encoded.
  final bool isRawRgba;

  /// The EXIF to write into the JPEG made from raw pixels: the original's
  /// data with its small preview picture removed. Null when there is none
  /// or when [bytes] are already encoded.
  final img.ExifData? exif;

  const RenderResult({
    required this.bytes,
    required this.width,
    required this.height,
    this.isRawRgba = false,
    this.exif,
  });
}

/// Thrown when a photo cannot be turned into a picture at all.
///
/// The editor catches it and shows a message, because a broken or
/// unsupported file must never take the app down.
final class ImageRenderException extends FeatureException {
  const ImageRenderException(super.message, {super.cause});
}

/// Turns an [EditSession] into real pixels.
///
/// The stages always run in the same order, on the preview and on the saved
/// copy alike:
///
/// 1. geometry — perspective, straighten, quarter turns, flips, crop
/// 2. redaction — blur, pixelate, or blackout on the visible image
/// 3. tone and filter — the lookup tables plus saturation and vibrance
/// 4. markup — doodles, shapes, and text
/// 5. watermark — the stamp, last so nothing covers it
///
/// Nothing in this class touches the file system. It takes bytes and gives
/// bytes back, which is what lets the whole render run in an isolate.
class ImageRenderPipeline {
  final CropTransformService _cropService;
  final ToneAdjustmentService _toneService;
  final FilterPresetService _filterService;
  final RedactionService _redactionService;
  final SelectiveMaskService _maskService;
  final HslService _hslService;
  final MarkupRenderService _markupService;
  final WatermarkService _watermarkService;

  const ImageRenderPipeline({
    CropTransformService cropService = const CropTransformService(),
    ToneAdjustmentService toneService = const ToneAdjustmentService(),
    FilterPresetService filterService = const FilterPresetService(),
    RedactionService redactionService = const RedactionService(),
    SelectiveMaskService maskService = const SelectiveMaskService(),
    HslService hslService = const HslService(),
    MarkupRenderService markupService = const MarkupRenderService(),
    WatermarkService watermarkService = const WatermarkService(),
  }) : _cropService = cropService,
       _toneService = toneService,
       _filterService = filterService,
       _redactionService = redactionService,
       _maskService = maskService,
       _hslService = hslService,
       _markupService = markupService,
       _watermarkService = watermarkService;

  /// Renders [request] on a background isolate.
  ///
  /// A full-resolution photo takes long enough that doing it on the UI thread
  /// would freeze the screen, so every call goes through `compute`.
  Future<RenderResult> renderInBackground(RenderRequest request) {
    return compute(_renderEntryPoint, request);
  }

  /// Makes the small working copy the live preview is drawn from, on a
  /// background isolate.
  ///
  /// Decoding a full camera photo in Dart is slow, so it is done once when
  /// the editor opens rather than on every slider move or filter tap.
  Future<Uint8List> prepareSourceInBackground(Uint8List bytes, int maxSide) {
    return compute(_prepareSourceEntryPoint, (bytes: bytes, maxSide: maxSide));
  }

  /// Shrinks [bytes] so the longest side is no more than [maxSide].
  ///
  /// A photo that is already small enough comes back unchanged, so nothing is
  /// re-encoded for no reason. Every edit is stored as fractions of the image
  /// size, so a render from this copy looks the same as the full-size save,
  /// only smaller. Throws [ImageRenderException] on unreadable bytes.
  Uint8List prepareSource(Uint8List bytes, int maxSide) {
    final decoded = decode(bytes);
    if (maxSide <= 0 || math.max(decoded.width, decoded.height) <= maxSide) {
      return bytes;
    }
    final small = _fitWithin(decoded, maxSide);
    // PNG keeps transparency; everything else is a near-lossless JPEG,
    // which decodes far faster than a PNG on every preview render.
    return small.numChannels == 4
        ? img.encodePng(small)
        : img.encodeJpg(small, quality: 95);
  }

  /// Renders one small picture per entry of [presets], on a background
  /// isolate, for the filter strip.
  Future<List<Uint8List>> renderFilterThumbnailsInBackground(
    Uint8List sourceBytes,
    int side,
    List<FilterPreset> presets,
  ) {
    return compute(_thumbnailsEntryPoint, (
      bytes: sourceBytes,
      side: side,
      presets: presets.map((preset) => preset.toMap()).toList(),
    ));
  }

  /// Renders one small picture per entry of [presets] on the calling thread.
  ///
  /// The photo is decoded and shrunk once, then each look is applied to its
  /// own copy. Throws [ImageRenderException] on unreadable bytes.
  List<Uint8List> renderFilterThumbnails(
    Uint8List sourceBytes,
    int side,
    List<FilterPreset> presets,
  ) {
    final base = _fitWithin(decode(sourceBytes), side);
    return [
      for (final preset in presets)
        img.encodeJpg(
          applyToneAndFilter(
            base.clone(),
            EditSession(mediaId: '', filter: preset),
          ),
          quality: 85,
        ),
    ];
  }

  /// Renders [request] on the calling thread.
  ///
  /// Used by the isolate entry point and by the tests. Application code
  /// should prefer [renderInBackground].
  RenderResult render(RenderRequest request) {
    final decoded = decode(request.sourceBytes);
    final session = EditSession.fromJson(request.sessionJson);

    var image = renderImage(
      decoded,
      session,
      logoBytes: request.logoBytes,
      captureDate: request.captureDate,
    );

    final maxSide = request.maxSide;
    if (maxSide != null && maxSide > 0) {
      image = _fitWithin(image, maxSide);
    }

    if (request.pixelsForJpeg && request.format == RenderFormat.jpeg) {
      removeEmbeddedThumbnail(image);
      final exif = image.exif;
      return RenderResult(
        bytes: toRgba(image),
        width: image.width,
        height: image.height,
        isRawRgba: true,
        exif: exif.isEmpty ? null : exif,
      );
    }

    return RenderResult(
      bytes: encode(image, request.format, request.quality),
      width: image.width,
      height: image.height,
    );
  }

  /// Writes [exif] into an already encoded [jpeg], or returns [jpeg] as it
  /// is when there is nothing to write or the writing fails.
  ///
  /// A copy without its date or camera details is still a good copy, so a
  /// failure here never fails the save.
  Uint8List addExifToJpeg(Uint8List jpeg, img.ExifData? exif) {
    if (exif == null || exif.isEmpty) return jpeg;
    try {
      return img.injectJpgExif(jpeg, exif) ?? jpeg;
    } catch (_) {
      // Safe to ignore: the picture itself is fine without the metadata.
      return jpeg;
    }
  }

  /// Runs every stage of [session] on an already decoded [image].
  ///
  /// Some stages change [image] in place, so pass a copy when the original
  /// must be kept (the preview worker does).
  img.Image renderImage(
    img.Image image,
    EditSession session, {
    Uint8List? logoBytes,
    DateTime? captureDate,
  }) {
    var result = applyGeometry(image, session);
    result = _redactionService.applyAll(result, session.redactions);
    result = _maskService.applyMasks(result, session.selectiveMasks);
    result = applyToneAndFilter(result, session);
    result = _markupService.drawLayers(result, session.markup);
    return applyWatermark(
      result,
      session.watermark,
      logoBytes: logoBytes,
      captureDate: captureDate,
    );
  }

  /// [image] as 4 bytes per pixel in R, G, B, A order, ready to draw.
  Uint8List toRgba(img.Image image) {
    final bytes = rawRgbBytes(image);
    if (bytes != null) {
      // Plain 8-bit buffer: copy it across directly, adding solid alpha
      // when there is none. Far faster than the package's general convert.
      if (image.numChannels == 4) return Uint8List.fromList(bytes);
      final out = Uint8List(image.width * image.height * 4);
      for (var i = 0, o = 0; i + 2 < bytes.length; i += 3, o += 4) {
        out[o] = bytes[i];
        out[o + 1] = bytes[i + 1];
        out[o + 2] = bytes[i + 2];
        out[o + 3] = 255;
      }
      return out;
    }
    final rgba = image.convert(
      format: img.Format.uint8,
      numChannels: 4,
      alpha: 255,
    );
    return Uint8List.fromList(rgba.getBytes(order: img.ChannelOrder.rgba));
  }

  /// Decodes photo bytes, or throws [ImageRenderException] if it cannot.
  ///
  /// A corrupt or unsupported file is a normal thing to meet on a device, so
  /// the failure is a plain exception the editor can turn into a message.
  img.Image decode(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const ImageRenderException('The image file is empty');
    }
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        throw const ImageRenderException('The image format is not supported');
      }
      return decoded;
    } on ImageRenderException {
      rethrow;
    } catch (error) {
      throw ImageRenderException('The image could not be read', cause: error);
    }
  }

  /// Encodes [image] in [format].
  ///
  /// The original's embedded EXIF preview is dropped first, or the saved
  /// copy's gallery thumbnail would show the photo before the edit.
  Uint8List encode(img.Image image, RenderFormat format, int quality) {
    removeEmbeddedThumbnail(image);
    switch (format) {
      case RenderFormat.jpeg:
        return img.encodeJpg(image, quality: quality.clamp(1, 100));
      case RenderFormat.png:
        return img.encodePng(image);
    }
  }

  /// Runs the perspective, straighten, rotation, flip, and crop stages.
  img.Image applyGeometry(img.Image image, EditSession session) {
    final transform = session.crop;
    if (transform.isIdentity) return image;

    var result = image;

    // 1. Perspective: pull the four corners out to the full rectangle.
    if (!transform.perspective.isIdentity) {
      final corners = _cropService.perspectiveCorners(
        transform.perspective,
        PixelSize(result.width, result.height),
      );
      result = img.copyRectify(
        result,
        topLeft: img.Point(corners[0][0], corners[0][1]),
        topRight: img.Point(corners[1][0], corners[1][1]),
        bottomRight: img.Point(corners[2][0], corners[2][1]),
        bottomLeft: img.Point(corners[3][0], corners[3][1]),
        interpolation: img.Interpolation.linear,
      );
    }

    // 2. Straighten, then cut off the blank corners the tilt leaves behind.
    final straighten = _cropService.clampStraighten(
      transform.straightenDegrees,
    );
    if (straighten.abs() > 0.0001) {
      final before = PixelSize(result.width, result.height);
      result = img.copyRotate(result, angle: straighten);
      final inner = _cropService.largestInnerRect(before, straighten);
      result = _safeCrop(result, inner);
    }

    // 3. Quarter turns and mirroring.
    final turns = _cropService.normalizeQuarterTurns(transform.quarterTurns);
    if (turns != 0) {
      result = img.copyRotate(result, angle: turns * 90);
    }
    if (transform.flipHorizontal && transform.flipVertical) {
      result = img.copyFlip(result, direction: img.FlipDirection.both);
    } else if (transform.flipHorizontal) {
      result = img.copyFlip(result, direction: img.FlipDirection.horizontal);
    } else if (transform.flipVertical) {
      result = img.copyFlip(result, direction: img.FlipDirection.vertical);
    }

    // 4. The crop box the user dragged, applied last so it is in the same
    //    coordinates the editor was showing.
    //    A chosen shape (e.g. "Square") is checked again against the real
    //    pixel size here, so the saved file always matches the chip even if
    //    the size the screen worked with was off.
    final size = PixelSize(result.width, result.height);
    var cropRect = transform.rect;
    if (transform.aspectPreset != CropAspectPreset.free &&
        transform.aspectPreset != CropAspectPreset.original) {
      cropRect = _cropService.applyAspectRatio(
        cropRect,
        _cropService.ratioFor(transform.aspectPreset, size),
        size,
      );
    }
    if (!cropRect.isFull) {
      final rect = _cropService.toPixelRect(cropRect, size);
      result = _safeCrop(result, rect);
    }

    return result;
  }

  /// Runs the tone sliders, the curves, and the chosen filter.
  ///
  /// The manual sliders and the preset are added together first, so the two
  /// stages become a single pass over the pixels.
  img.Image applyToneAndFilter(img.Image image, EditSession session) {
    final definition = _filterService.resolve(session.filter);
    final combined = combineAdjustments(session.tone, definition.adjustments);
    final monochrome = _filterService.monochromeStrength(session.filter);
    final tintStrength = definition.tintStrength.clamp(0.0, 1.0);

    if (combined.isNeutral && monochrome <= 0 && tintStrength <= 0) {
      return image;
    }

    final tables = _toneService.buildTables(combined);

    final tintRed = (definition.tintArgb >> 16) & 0xFF;
    final tintGreen = (definition.tintArgb >> 8) & 0xFF;
    final tintBlue = definition.tintArgb & 0xFF;

    final out = Int32List(3);
    final shader = _PixelShader(
      toneService: _toneService,
      tables: tables,
      monochrome: monochrome,
      tintStrength: tintStrength,
      tintRed: tintRed,
      tintGreen: tintGreen,
      tintBlue: tintBlue,
    );

    final bytes = rawRgbBytes(image);
    if (bytes != null) {
      // Fast path: plain 8-bit RGB or RGBA, changed straight in the buffer.
      final step = image.numChannels;
      for (var i = 0; i + 2 < bytes.length; i += step) {
        shader.shade(bytes[i], bytes[i + 1], bytes[i + 2], out);
        bytes[i] = out[0];
        bytes[i + 1] = out[1];
        bytes[i + 2] = out[2];
      }
    } else {
      for (final pixel in image) {
        shader.shade(
          pixel.r.round().clamp(0, 255),
          pixel.g.round().clamp(0, 255),
          pixel.b.round().clamp(0, 255),
          out,
        );
        pixel
          ..r = out[0]
          ..g = out[1]
          ..b = out[2];
      }
    }

    // HSL colour tuner runs after the main tone loop so the user's
    // per-colour adjustments see the already-graded image.
    if (!combined.hslAdjustments.isNeutral) {
      image = _hslService.applyHsl(image, combined.hslAdjustments);
    }

    return image;
  }

  /// Stamps the watermark on, as the very last thing drawn.
  img.Image applyWatermark(
    img.Image image,
    WatermarkConfig config, {
    Uint8List? logoBytes,
    DateTime? captureDate,
  }) {
    if (config.isNone) return image;

    final size = PixelSize(image.width, image.height);
    final height = _watermarkService.heightInPixels(config.scale, size);

    if (config.mode == WatermarkMode.logo) {
      if (logoBytes == null || logoBytes.isEmpty) return image;
      img.Image? logo;
      try {
        logo = img.decodeImage(logoBytes);
      } catch (_) {
        // Safe to ignore: an unreadable logo means no watermark, never a failed
        // save.
        logo = null;
      }
      if (logo == null) return image;

      final target = _watermarkService.logoSize(
        logoNativeSize: PixelSize(logo.width, logo.height),
        targetHeight: height,
      );
      final resized = img.copyResize(
        logo,
        width: target.width,
        height: target.height,
        interpolation: img.Interpolation.cubic,
      );
      final placement = _watermarkService.placement(
        config: config,
        imageSize: size,
        contentWidth: resized.width,
        contentHeight: resized.height,
      );
      return img.compositeImage(
        image,
        resized,
        dstX: placement.left,
        dstY: placement.top,
      );
    }

    final text = _watermarkService.resolveText(
      config,
      captureDate: captureDate,
    );
    if (text.isEmpty) return image;

    final alpha = _watermarkService.alphaFor(config.opacity);
    final tinted = (alpha << 24) | (config.colorArgb & 0x00FFFFFF);
    final raster = _markupService.rasterizeText(
      text: text,
      targetHeight: height,
      colorArgb: tinted,
    );
    if (raster == null) return image;

    final placement = _watermarkService.placement(
      config: config,
      imageSize: size,
      contentWidth: raster.width,
      contentHeight: raster.height,
    );
    return img.compositeImage(
      image,
      raster,
      dstX: placement.left,
      dstY: placement.top,
    );
  }

  /// Adds a preset's slider positions on top of the user's own.
  ///
  /// Values are added and then pulled back into the -1 to 1 range, so a
  /// strong preset on top of a strong slider cannot run off the scale. The
  /// user's curves always win, because a preset never sets one.
  ToneAdjustments combineAdjustments(
    ToneAdjustments user,
    ToneAdjustments preset,
  ) {
    if (preset.isNeutral) return user;

    double add(double a, double b) => (a + b).clamp(-1.0, 1.0);

    return user.copyWith(
      exposure: add(user.exposure, preset.exposure),
      contrast: add(user.contrast, preset.contrast),
      highlights: add(user.highlights, preset.highlights),
      shadows: add(user.shadows, preset.shadows),
      temperature: add(user.temperature, preset.temperature),
      tint: add(user.tint, preset.tint),
      vibrance: add(user.vibrance, preset.vibrance),
      saturation: add(user.saturation, preset.saturation),
    );
  }

  /// The size a preview should be rendered at for a source of [size].
  ///
  /// Shrinking the preview is what keeps the sliders smooth: the same maths
  /// runs, just on far fewer pixels.
  int previewMaxSide(PixelSize size) {
    final longest = math.max(size.width, size.height);
    if (longest <= AppConstants.editorPreviewMaxSide) return longest;
    return AppConstants.editorPreviewMaxSide;
  }

  /// Shrinks [image] so its longest side is no more than [maxSide].
  img.Image _fitWithin(img.Image image, int maxSide) {
    final longest = math.max(image.width, image.height);
    if (longest <= maxSide) return image;

    final scale = maxSide / longest;
    return img.copyResize(
      image,
      width: math.max(1, (image.width * scale).round()),
      height: math.max(1, (image.height * scale).round()),
      interpolation: img.Interpolation.average,
    );
  }

  /// Crops [image] to [rect], never asking for pixels that are not there.
  img.Image _safeCrop(img.Image image, PixelRect rect) {
    final left = rect.left.clamp(0, math.max(0, image.width - 1)).toInt();
    final top = rect.top.clamp(0, math.max(0, image.height - 1)).toInt();
    final width = rect.width.clamp(1, image.width - left);
    final height = rect.height.clamp(1, image.height - top);

    return img.copyCrop(image, x: left, y: top, width: width, height: height);
  }
}

/// One pixel's tone, filter, tint and colour change, with every setting
/// worked out once for the whole photo.
///
/// A plain class rather than a closure, so the compiled code can call it
/// cheaply for each pixel. Both pixel loops use it, so they can never give
/// different results.
final class _PixelShader {
  final ToneAdjustmentService toneService;
  final Uint8List red;
  final Uint8List green;
  final Uint8List blue;
  final double saturation;
  final double vibrance;
  final bool needsColorPass;
  final double monochrome;
  final double tintStrength;
  final int tintRed;
  final int tintGreen;
  final int tintBlue;

  _PixelShader({
    required this.toneService,
    required ToneLookupTables tables,
    required this.monochrome,
    required this.tintStrength,
    required this.tintRed,
    required this.tintGreen,
    required this.tintBlue,
  }) : red = tables.red,
       green = tables.green,
       blue = tables.blue,
       saturation = tables.saturation,
       vibrance = tables.vibrance,
       needsColorPass = tables.needsColorPass;

  static int _mix(int from, int to, double amount) =>
      ToneAdjustmentService.clampByte((from + (to - from) * amount).round());

  static double _luminance(int r, int g, int b) =>
      0.299 * r + 0.587 * g + 0.114 * b;

  /// Writes the changed red, green and blue of one pixel into [out].
  void shade(int r, int g, int b, Int32List out) {
    var rr = red[r];
    var gg = green[g];
    var bb = blue[b];

    if (monochrome > 0) {
      final grey = _luminance(rr, gg, bb).round();
      rr = _mix(rr, grey, monochrome);
      gg = _mix(gg, grey, monochrome);
      bb = _mix(bb, grey, monochrome);
    }

    if (tintStrength > 0) {
      // The tint keeps the pixel's own brightness and only borrows the
      // preset's hue, so a sepia photo still has light and dark areas.
      final grey = _luminance(rr, gg, bb) / 255;
      rr = _mix(rr, (tintRed * grey).round(), tintStrength);
      gg = _mix(gg, (tintGreen * grey).round(), tintStrength);
      bb = _mix(bb, (tintBlue * grey).round(), tintStrength);
    }

    if (needsColorPass) {
      toneService.applyColorSanitizedInto(
        out,
        rr,
        gg,
        bb,
        saturation,
        vibrance,
      );
    } else {
      out[0] = rr;
      out[1] = gg;
      out[2] = bb;
    }
  }
}

/// The isolate entry point. It must be a top level function.
RenderResult _renderEntryPoint(RenderRequest request) {
  return const ImageRenderPipeline().render(request);
}

/// The isolate entry point for [ImageRenderPipeline.prepareSource].
Uint8List _prepareSourceEntryPoint(({Uint8List bytes, int maxSide}) request) {
  return const ImageRenderPipeline().prepareSource(
    request.bytes,
    request.maxSide,
  );
}

/// The isolate entry point for [ImageRenderPipeline.renderFilterThumbnails].
List<Uint8List> _thumbnailsEntryPoint(
  ({Uint8List bytes, int side, List<Map<String, dynamic>> presets}) request,
) {
  return const ImageRenderPipeline().renderFilterThumbnails(
    request.bytes,
    request.side,
    request.presets.map(FilterPreset.fromMap).toList(),
  );
}
