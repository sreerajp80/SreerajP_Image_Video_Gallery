import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_sreerajp_imgvidgal/core/logging/app_logger.dart';
import 'package:video_player/video_player.dart';

/// Where a video is played from: a `content://` uri (the gallery) or a file
/// in the app's own folder (the vault's decrypted working file).
@immutable
class VideoSource {
  final Uri? contentUri;
  final String? filePath;

  const VideoSource.contentUri(Uri uri) : contentUri = uri, filePath = null;

  const VideoSource.file(String path) : contentUri = null, filePath = path;
}

/// Builds a not-yet-initialized controller for [source] drawn with
/// [viewType]. A parameter so tests can hand in fake controllers.
typedef VideoControllerFactory =
    VideoPlayerController Function(VideoSource source, VideoViewType viewType);

/// Opens video players, falling back to the platform-view player on phones
/// where the normal one cannot start.
///
/// The normal player draws into a Flutter texture. With Flutter's Impeller
/// renderer that texture is an `ImageReader` surface, and some hardware
/// decoders (seen on a MediaTek phone with Android 10) cannot allocate their
/// output buffers on it: every video then fails with "start failed". The
/// platform-view player lets the decoder draw straight into an Android
/// `SurfaceView` and works there.
///
/// The platform view is only a fallback, because `video_player` does not yet
/// recommend it on Android (flutter/flutter#164899: a platform-view video can
/// stay drawn over other UI after its page scrolls away, until the player is
/// disposed). Once it was needed, it is used straight away for the rest of
/// the app run, so later videos do not pay for a failed start first.
class VideoControllerOpener {
  final VideoControllerFactory _create;

  bool _usePlatformView = false;

  VideoControllerOpener({VideoControllerFactory? create})
    : _create = create ?? _defaultCreate;

  /// Whether this phone has been found to need the platform-view player.
  bool get usesPlatformView => _usePlatformView;

  /// Returns an initialized controller for [source].
  ///
  /// Throws what the last attempt threw when the video cannot be played
  /// either way; every controller that failed has been disposed.
  Future<VideoPlayerController> open(VideoSource source) async {
    if (_usePlatformView) {
      return _initialized(source, VideoViewType.platformView);
    }
    try {
      return await _initialized(source, VideoViewType.textureView);
    } catch (_) {
      // A broken file fails both ways; only a surface problem is helped by
      // the second try. Nothing about the file is logged.
      AppLogger.warning('Video player could not start; trying platform view');
    }
    final controller = await _initialized(source, VideoViewType.platformView);
    _usePlatformView = true;
    AppLogger.info('Video playback uses the platform view on this phone');
    return controller;
  }

  /// [open] for a file in the app's own folder, such as the vault's
  /// decrypted working file.
  Future<VideoPlayerController> openFile(String path) =>
      open(VideoSource.file(path));

  Future<VideoPlayerController> _initialized(
    VideoSource source,
    VideoViewType viewType,
  ) async {
    final controller = _create(source, viewType);
    try {
      await controller.initialize();
      return controller;
    } catch (_) {
      try {
        await controller.dispose();
      } catch (_) {
        // Safe to ignore: the controller never started, so there is nothing
        // left to free that matters.
      }
      rethrow;
    }
  }

  static VideoPlayerController _defaultCreate(
    VideoSource source,
    VideoViewType viewType,
  ) {
    final uri = source.contentUri;
    if (uri != null) {
      return VideoPlayerController.contentUri(uri, viewType: viewType);
    }
    return VideoPlayerController.file(
      File(source.filePath!),
      viewType: viewType,
    );
  }
}
