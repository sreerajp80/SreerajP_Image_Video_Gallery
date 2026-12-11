import 'package:flutter/services.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';

/// Thrown when the platform encoder cannot produce a picture.
final class ImageCodecException extends FeatureException {
  const ImageCodecException(super.message, {super.cause});
}

/// Dart side of the small native encoder channel.
///
/// The Dart `image` package can read WEBP but has no WEBP writer, while
/// Android's own `Bitmap.compress` has one built in. Android's JPEG writer
/// is also many times faster than the Dart one, so the editor's full-size
/// save uses it too. Everything else in the converter stays in Dart.
class ImageCodecChannel {
  final MethodChannel _channel;

  ImageCodecChannel({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel(AppConstants.imageToolsChannelName);

  /// Encodes raw pixels as WEBP.
  ///
  /// [pixels] is straight RGBA, four bytes per pixel, row by row — the shape
  /// the `image` package hands back — so no second decode is needed on the
  /// Android side.
  ///
  /// [quality] is 0 to 100 and is ignored when [lossless] is true.
  Future<Uint8List> encodeWebp({
    required Uint8List pixels,
    required int width,
    required int height,
    required int quality,
    bool lossless = false,
  }) async {
    if (width <= 0 || height <= 0) {
      throw const ImageCodecException('The picture has no size');
    }
    if (pixels.length != width * height * 4) {
      throw const ImageCodecException(
        'The pixel data does not match the picture size',
      );
    }

    try {
      final result = await _channel.invokeMethod<Uint8List>('encodeWebp', {
        'pixels': pixels,
        'width': width,
        'height': height,
        'quality': quality.clamp(0, 100),
        'lossless': lossless,
      });
      if (result == null || result.isEmpty) {
        throw const ImageCodecException('The WEBP encoder returned nothing');
      }
      return result;
    } on ImageCodecException {
      rethrow;
    } on MissingPluginException {
      throw const ImageCodecException(
        'WEBP saving is not available on this device',
      );
    } on PlatformException catch (error) {
      throw ImageCodecException(
        'The picture could not be saved as WEBP: ${error.message ?? error.code}',
      );
    }
  }

  /// Encodes raw pixels as JPEG with Android's own encoder.
  ///
  /// [pixels] is straight RGBA, four bytes per pixel, row by row. No EXIF is
  /// written here; the caller adds the metadata it wants to keep.
  Future<Uint8List> encodeJpeg({
    required Uint8List pixels,
    required int width,
    required int height,
    required int quality,
  }) async {
    if (width <= 0 || height <= 0) {
      throw const ImageCodecException('The picture has no size');
    }
    if (pixels.length != width * height * 4) {
      throw const ImageCodecException(
        'The pixel data does not match the picture size',
      );
    }

    try {
      final result = await _channel.invokeMethod<Uint8List>('encodeJpeg', {
        'pixels': pixels,
        'width': width,
        'height': height,
        'quality': quality.clamp(1, 100),
      });
      if (result == null || result.isEmpty) {
        throw const ImageCodecException('The JPEG encoder returned nothing');
      }
      return result;
    } on ImageCodecException {
      rethrow;
    } on MissingPluginException {
      throw const ImageCodecException('Native JPEG saving is not available');
    } on PlatformException catch (error) {
      throw ImageCodecException(
        'The picture could not be saved as JPEG: ${error.message ?? error.code}',
      );
    }
  }

  /// Makes an upright PNG copy of the gallery picture at [uri] in the app's
  /// private cache, at most [maxSide] pixels on its longest side, and returns
  /// the copy's path.
  ///
  /// Android opens the picture through MediaStore and decodes it, so the
  /// copy can always be read by tools that need a file. The caller deletes
  /// the copy when done (see `ToolImageStager`).
  ///
  /// Throws [ImageCodecException] when the picture cannot be opened or
  /// decoded.
  Future<String> stageAsPng({required String uri, required int maxSide}) async {
    if (uri.trim().isEmpty) {
      throw const ImageCodecException('The picture has no link');
    }
    if (maxSide <= 0) {
      throw const ImageCodecException('The size limit must be positive');
    }

    try {
      final path = await _channel.invokeMethod<String>('stageImageAsPng', {
        'uri': uri,
        'maxSide': maxSide,
      });
      if (path == null || path.isEmpty) {
        throw const ImageCodecException('No working copy was made');
      }
      return path;
    } on ImageCodecException {
      rethrow;
    } on MissingPluginException {
      throw const ImageCodecException('Working copies are not available');
    } on PlatformException catch (error) {
      throw ImageCodecException(
        'The working copy could not be made: ${error.code}',
      );
    }
  }
}
