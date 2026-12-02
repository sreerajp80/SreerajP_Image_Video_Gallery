import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/video/video_clip_info.dart';
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';

/// Thrown when a video tool cannot finish its job.
///
/// Damaged clips, formats the device cannot demux, and files that have been
/// deleted since the scan all arrive here. The screen turns it into a
/// message; it never takes the app down.
final class VideoToolsException extends FeatureException {
  const VideoToolsException(super.message, {super.cause});
}

/// What a trim produced: its size and where it was written.
@immutable
class TrimOutput {
  final int bytes;
  final String path;

  const TrimOutput({required this.bytes, required this.path});
}

/// Dart side of the native video tools channel.
///
/// Video work cannot be done in Dart, and the project allows no video
/// processing package, so all three jobs use Android's own APIs:
/// `MediaMetadataRetriever` for clip facts and single frames, and
/// `MediaExtractor` with `MediaMuxer` for a trim that copies the compressed
/// packets across without re-encoding them.
class VideoToolsChannel {
  final MethodChannel _channel;

  VideoToolsChannel({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel(AppConstants.videoToolsChannelName);

  /// Reads the length, size, rotation, and frame rate of a clip.
  ///
  /// [uri] is the clip's `content://` uri. When given, Android reads the
  /// clip through it; that is the only way that works for shared folders on
  /// Android 10. [path] alone is enough for a file in the app's own folder.
  Future<VideoClipInfo> readClipInfo(String path, {String? uri}) async {
    final map = await _invoke<Map<Object?, Object?>>('readClipInfo', {
      'path': path,
      'uri': ?_contentUri(uri),
    });
    if (map == null) return VideoClipInfo.unknown;
    return VideoClipInfo.fromMap(Map<String, dynamic>.from(map));
  }

  /// Pulls one frame out of a clip as JPEG bytes.
  ///
  /// [positionMs] is where in the clip to look. The frame returned is the
  /// closest one the device can give, which for most clips is the nearest
  /// key frame rather than the exact millisecond.
  ///
  /// [maxSide] shrinks the frame before it crosses the channel, which keeps
  /// a 4K clip from sending 8 megabytes per frame during a GIF export.
  ///
  /// [uri] works as for [readClipInfo].
  Future<Uint8List> grabFrame({
    required String path,
    required int positionMs,
    required int maxSide,
    String? uri,
  }) async {
    final bytes = await _invoke<Uint8List>('grabFrame', {
      'path': path,
      'uri': ?_contentUri(uri),
      'positionMs': positionMs < 0 ? 0 : positionMs,
      'maxSide': maxSide,
    });
    if (bytes == null || bytes.isEmpty) {
      throw const VideoToolsException('No frame could be read at that point');
    }
    return bytes;
  }

  /// Copies the part of a clip between [startMs] and [endMs] into a new file.
  ///
  /// Nothing is re-encoded, so there is no quality loss. Android starts the
  /// copy at the last key frame at or before [startMs], which is what makes
  /// the operation both lossless and fast.
  ///
  /// The clip is read through [sourceUri] when given (see [readClipInfo]).
  /// On Android 10+ the new clip is added through MediaStore as
  /// [displayName] in [relativePath] (e.g. `DCIM/Camera`); Android checks
  /// the folder again. Android 9 and older write to [targetPath].
  ///
  /// Returns the size and where the clip actually went (MediaStore may rename
  /// it on a clash).
  Future<TrimOutput> trim({
    required String sourcePath,
    required String targetPath,
    required int startMs,
    required int endMs,
    String? sourceUri,
    String? displayName,
    String? mimeType,
    String? relativePath,
  }) async {
    final result = await _invoke<Map<Object?, Object?>>('trim', {
      'sourcePath': sourcePath,
      'targetPath': targetPath,
      'startMs': startMs,
      'endMs': endMs,
      'sourceUri': ?_contentUri(sourceUri),
      'displayName': ?displayName,
      'mimeType': ?mimeType,
      'relativePath': ?relativePath,
    });
    final bytes = (result?['bytes'] as num?)?.toInt() ?? 0;
    if (bytes <= 0) {
      throw const VideoToolsException('The trimmed clip came out empty');
    }
    final path = result?['path'] as String?;
    return TrimOutput(
      bytes: bytes,
      path: path == null || path.isEmpty ? targetPath : path,
    );
  }

  /// [uri] when it is a `content://` uri, else null (Android refuses others).
  static String? _contentUri(String? uri) =>
      uri != null && uri.startsWith('content://') ? uri : null;

  /// Runs one channel call and turns every platform failure into a
  /// [VideoToolsException].
  Future<T?> _invoke<T>(String method, Map<String, dynamic> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw const VideoToolsException(
        'Video tools are not available on this device',
      );
    } on PlatformException catch (error) {
      throw VideoToolsException(error.message ?? error.code);
    }
  }
}
