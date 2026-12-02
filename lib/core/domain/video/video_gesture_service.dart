import 'dart:ui';

import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';

/// What a gesture over the video surface is currently doing.
enum VideoGestureKind {
  /// No gesture is active.
  none,

  /// A vertical drag on the left half changes screen brightness.
  brightness,

  /// A vertical drag on the right half changes player volume.
  volume,

  /// A double tap on the right half skipped forward.
  seekForward,

  /// A double tap on the left half skipped back.
  seekBackward,
}

/// Turns finger movement over the video into brightness, volume, or a skip.
///
/// A sideways drag is deliberately not handled here: it belongs to the page
/// view, so the user can swipe to the next item while a clip is open.
///
/// Every method is a pure calculation over numbers, so the gesture rules are
/// unit tested with no player, no screen, and no device.
class VideoGestureService {
  const VideoGestureService();

  /// Decides what a vertical drag changes from where it started.
  ///
  /// Left half changes brightness, right half changes volume, the same
  /// convention most video apps use.
  VideoGestureKind classify({
    required Offset startPosition,
    required Size surfaceSize,
  }) {
    if (surfaceSize.width <= 0 || surfaceSize.height <= 0) {
      return VideoGestureKind.none;
    }
    return startPosition.dx < surfaceSize.width / 2
        ? VideoGestureKind.brightness
        : VideoGestureKind.volume;
  }

  /// Whether a double tap at [tapX] skips forward (right half) or back.
  ///
  /// Returns [VideoGestureKind.none] for a surface with no width.
  VideoGestureKind doubleTapKind({
    required double tapX,
    required double surfaceWidth,
  }) {
    if (surfaceWidth <= 0 || tapX.isNaN) return VideoGestureKind.none;
    return tapX < surfaceWidth / 2
        ? VideoGestureKind.seekBackward
        : VideoGestureKind.seekForward;
  }

  /// The position after a double-tap skip of [kind].
  ///
  /// Moves `AppConstants.videoDoubleTapSeekSeconds` forward or back and stays
  /// inside the clip. Any other kind leaves the position where it is.
  Duration doubleTapSeek({
    required VideoGestureKind kind,
    required Duration position,
    required Duration duration,
  }) {
    const step = Duration(seconds: AppConstants.videoDoubleTapSeekSeconds);
    switch (kind) {
      case VideoGestureKind.seekForward:
        return _clampPosition(position + step, duration);
      case VideoGestureKind.seekBackward:
        return _clampPosition(position - step, duration);
      case VideoGestureKind.none:
      case VideoGestureKind.brightness:
      case VideoGestureKind.volume:
        return _clampPosition(position, duration);
    }
  }

  /// The new brightness or volume after a vertical drag of [deltaY] pixels.
  ///
  /// Dragging up raises the level, which is why the delta is subtracted: on a
  /// screen, y grows downward.
  double applyLevelDrag({
    required double currentLevel,
    required double deltaY,
  }) {
    if (deltaY.isNaN || currentLevel.isNaN) return clampLevel(currentLevel);
    final change = -deltaY / AppConstants.videoLevelDragReferencePx;
    return clampLevel(currentLevel + change);
  }

  /// Keeps a brightness or volume level between 0 and 1.
  double clampLevel(double level) {
    if (level.isNaN) return 0;
    return level.clamp(0.0, 1.0);
  }

  /// The position under a tap on the seek bar, given a 0..1 [fraction].
  Duration positionForFraction({
    required double fraction,
    required Duration duration,
  }) {
    if (duration <= Duration.zero || fraction.isNaN) return Duration.zero;
    final clamped = fraction.clamp(0.0, 1.0);
    return Duration(milliseconds: (duration.inMilliseconds * clamped).round());
  }

  /// Formats a position as `m:ss`, or `h:mm:ss` for a clip an hour or longer.
  ///
  /// This is digits and colons only, the same in every language, so it is built
  /// here instead of in the ARB files.
  String formatDuration(Duration value) {
    final safe = value.isNegative ? Duration.zero : value;
    final hours = safe.inHours;
    final minutes = safe.inMinutes.remainder(60);
    final seconds = safe.inSeconds.remainder(60);

    final secondsText = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$secondsText';
    }
    return '$minutes:$secondsText';
  }

  Duration _clampPosition(Duration target, Duration duration) {
    if (target.isNegative) return Duration.zero;
    if (duration <= Duration.zero) return Duration.zero;
    return target > duration ? duration : target;
  }
}
