import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/video/video_gesture_service.dart';

void main() {
  const service = VideoGestureService();
  const surface = Size(400, 800);

  group('classify', () {
    test('a vertical drag on the left half changes brightness', () {
      expect(
        service.classify(
          startPosition: const Offset(50, 400),
          surfaceSize: surface,
        ),
        VideoGestureKind.brightness,
      );
    });

    test('a vertical drag on the right half changes volume', () {
      expect(
        service.classify(
          startPosition: const Offset(350, 400),
          surfaceSize: surface,
        ),
        VideoGestureKind.volume,
      );
    });

    test('an empty surface means nothing', () {
      expect(
        service.classify(
          startPosition: const Offset(200, 400),
          surfaceSize: Size.zero,
        ),
        VideoGestureKind.none,
      );
    });
  });

  group('doubleTapKind', () {
    test('the right half skips forward', () {
      expect(
        service.doubleTapKind(tapX: 300, surfaceWidth: 400),
        VideoGestureKind.seekForward,
      );
    });

    test('the left half skips back', () {
      expect(
        service.doubleTapKind(tapX: 100, surfaceWidth: 400),
        VideoGestureKind.seekBackward,
      );
    });

    test('a surface with no width or a broken tap means nothing', () {
      expect(
        service.doubleTapKind(tapX: 100, surfaceWidth: 0),
        VideoGestureKind.none,
      );
      expect(
        service.doubleTapKind(tapX: double.nan, surfaceWidth: 400),
        VideoGestureKind.none,
      );
    });
  });

  group('doubleTapSeek', () {
    const duration = Duration(minutes: 1);
    const step = Duration(seconds: AppConstants.videoDoubleTapSeekSeconds);

    test('forward moves one step later', () {
      expect(
        service.doubleTapSeek(
          kind: VideoGestureKind.seekForward,
          position: const Duration(seconds: 20),
          duration: duration,
        ),
        const Duration(seconds: 20) + step,
      );
    });

    test('back moves one step earlier', () {
      expect(
        service.doubleTapSeek(
          kind: VideoGestureKind.seekBackward,
          position: const Duration(seconds: 30),
          duration: duration,
        ),
        const Duration(seconds: 30) - step,
      );
    });

    test('stays inside the clip', () {
      expect(
        service.doubleTapSeek(
          kind: VideoGestureKind.seekForward,
          position: const Duration(seconds: 55),
          duration: duration,
        ),
        duration,
      );
      expect(
        service.doubleTapSeek(
          kind: VideoGestureKind.seekBackward,
          position: const Duration(seconds: 3),
          duration: duration,
        ),
        Duration.zero,
      );
    });

    test('does nothing on a clip of unknown length', () {
      expect(
        service.doubleTapSeek(
          kind: VideoGestureKind.seekForward,
          position: Duration.zero,
          duration: Duration.zero,
        ),
        Duration.zero,
      );
    });

    test('a kind that is not a skip keeps the position', () {
      expect(
        service.doubleTapSeek(
          kind: VideoGestureKind.volume,
          position: const Duration(seconds: 12),
          duration: duration,
        ),
        const Duration(seconds: 12),
      );
    });
  });

  group('applyLevelDrag', () {
    test('dragging up raises the level', () {
      final result = service.applyLevelDrag(
        currentLevel: 0.5,
        deltaY: -AppConstants.videoLevelDragReferencePx / 2,
      );
      expect(result, closeTo(1.0, 0.0001));
    });

    test('dragging down lowers the level', () {
      final result = service.applyLevelDrag(
        currentLevel: 0.5,
        deltaY: AppConstants.videoLevelDragReferencePx / 2,
      );
      expect(result, closeTo(0.0, 0.0001));
    });

    test('never leaves the zero to one range', () {
      expect(service.applyLevelDrag(currentLevel: 1.0, deltaY: -5000), 1.0);
      expect(service.applyLevelDrag(currentLevel: 0.0, deltaY: 5000), 0.0);
    });

    test('survives a broken value', () {
      expect(
        service.applyLevelDrag(currentLevel: 0.4, deltaY: double.nan),
        0.4,
      );
      expect(service.clampLevel(double.nan), 0);
    });
  });

  group('positionForFraction', () {
    test('maps a fraction onto the clip', () {
      expect(
        service.positionForFraction(
          fraction: 0.5,
          duration: const Duration(seconds: 20),
        ),
        const Duration(seconds: 10),
      );
    });

    test('clamps a fraction outside zero to one', () {
      expect(
        service.positionForFraction(
          fraction: 3,
          duration: const Duration(seconds: 20),
        ),
        const Duration(seconds: 20),
      );
      expect(
        service.positionForFraction(
          fraction: -1,
          duration: const Duration(seconds: 20),
        ),
        Duration.zero,
      );
    });
  });

  group('formatDuration', () {
    test('shows minutes and seconds for a short clip', () {
      expect(service.formatDuration(const Duration(seconds: 5)), '0:05');
      expect(
        service.formatDuration(const Duration(minutes: 3, seconds: 7)),
        '3:07',
      );
    });

    test('adds hours for a long clip', () {
      expect(
        service.formatDuration(
          const Duration(hours: 1, minutes: 2, seconds: 3),
        ),
        '1:02:03',
      );
    });

    test('shows zero for a negative value', () {
      expect(service.formatDuration(const Duration(seconds: -5)), '0:00');
    });
  });
}
