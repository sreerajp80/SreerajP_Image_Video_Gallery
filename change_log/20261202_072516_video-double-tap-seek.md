# Video viewer: double-tap to skip, sideways swipe goes to the next item

Implements plan: `plans/20261202_072159_video-double-tap-seek.md`

## What changed

- `lib/core/domain/video/video_gesture_service.dart`
  - Removed the sideways-drag seek (`applySeekDrag` and the `seek` path in `classify`).
  - `classify` now takes only the start position and surface size: left half = brightness,
    right half = volume.
  - The `seek` enum value is replaced by `seekForward` and `seekBackward`.
  - New `doubleTapKind` (which half was tapped) and `doubleTapSeek` (new position,
    ±10 s, kept inside the clip).
- `lib/core/constants/app_constants.dart`: removed `videoSeekDragReferencePx` and
  `videoSeekDragMaxMs`; added `videoDoubleTapSeekSeconds` (10) and `videoSeekHudMs` (700).
- `lib/widgets/viewer/video_player_view.dart`: the video page now listens only for
  vertical drags (`onVerticalDrag*`) instead of drags in any direction (`onPan*`), so a
  sideways swipe reaches the page view. Added `onDoubleTapDown` / `onDoubleTap` to skip,
  with a short skip indicator hidden by a timer that is cancelled in `dispose`.
- `lib/widgets/viewer/gesture_hud.dart`: fast-forward or rewind icon for the two skip
  kinds, with the `m:ss / m:ss` label.
- `test/core/domain/video/video_gesture_service_test.dart`: removed the drag-seek tests;
  added tests for `classify`, `doubleTapKind` and `doubleTapSeek`.
- `docs/architecture.md`: the playback row now describes the video surface gestures.

No ARB changes: the indicator shows only an icon and digits.

## Checks

- `dart format`: no changes needed.
- `flutter analyze`: no issues.
- `flutter test`: all 2720 tests pass.
- Not yet checked on a real device (swipe, double tap, single-tap delay).

## Known trade-off

A single tap (show / hide controls) now waits about 300 ms, because Flutter has to rule
out a double tap first. This is the same in other players that have double-tap skip.
