# Video viewer: double-tap to skip, sideways swipe goes to the next item

**Status:** completed

## The issue

In the fullscreen viewer, a video page listens for a "pan" drag in any direction
(`onPanStart` / `onPanUpdate` / `onPanEnd` in `VideoPlayerView`). A sideways drag is
treated as a seek (scrub inside the clip). Because the video page claims the sideways
drag, the `PageView` behind it often does not get it, so it is hard to swipe to the
next or previous item while a video is open.

The owner wants the standard player behaviour instead:

- Double tap on the **right half** → forward 10 seconds.
- Double tap on the **left half** → back 10 seconds.
- A sideways swipe goes to the `PageView` (next / previous item).

## Files to change

| File | Change |
|------|--------|
| `lib/core/domain/video/video_gesture_service.dart` | Remove the sideways-seek rules (`seek` path in `classify`, `applySeekDrag`). `classify` now only picks brightness (left half) or volume (right half) for a vertical drag. Add `doubleTapSeek(...)`: from the tap x, surface width, position and duration, return the new position (±10 s, clamped to `0..duration`). Replace the `seek` enum value with `seekForward` and `seekBackward`. |
| `lib/core/constants/app_constants.dart` | Remove `videoSeekDragReferencePx` and `videoSeekDragMaxMs` (no longer used). Add `videoDoubleTapSeekSeconds = 10` and `videoSeekHudMs` (how long the "+10 s" indicator stays, about 700 ms). |
| `lib/widgets/viewer/video_player_view.dart` | Swap `onPan*` for `onVerticalDrag*` (brightness / volume only), so a horizontal drag is free for the `PageView`. Add `onDoubleTapDown` + `onDoubleTap` that call `doubleTapSeek` and then `_notifier.seekTo`. Show the HUD briefly after a double tap, then hide it with a timer (cancelled in `dispose`). |
| `lib/widgets/viewer/gesture_hud.dart` | Handle `seekForward` (fast-forward icon) and `seekBackward` (rewind icon), each with the `m:ss / m:ss` label as today. |
| `test/core/domain/video/video_gesture_service_test.dart` | Drop the `applySeekDrag` tests and the "sideways = seek" case. Add tests for `doubleTapSeek`: right half forwards, left half goes back, clamps at 0 and at the end, zero-length clip, zero-width surface. |
| `docs/architecture.md` | One line in the video player part: vertical drag = brightness/volume, double tap left/right = ∓10 s, sideways swipe = next item. |

No ARB changes: the HUD shows only an icon and digits (`1:20 / 4:05`), which are the
same in every language. The existing `tooltipSkipForward` / `tooltipSkipBackward`
strings stay on the control-bar buttons.

## The fix in short

1. Vertical drags keep brightness (left) and volume (right). Horizontal drags are no
   longer handled by the video page, so the `PageView` gets them.
2. Double tap: left half = back 10 s, right half = forward 10 s. The exact skip is
   worked out in `VideoGestureService` (pure maths, unit tested), never in the widget.
3. Scrubbing to an exact point is still possible with the seek bar in the controls.

## Trade-offs (honest)

- **Single tap gets a little slower.** Once a double-tap handler exists, Flutter waits
  about 300 ms to be sure a tap is not the first half of a double tap. So showing or
  hiding the controls with one tap will feel slightly delayed. Every player with
  double-tap skip (YouTube, VLC, MX Player) has this same delay.
- **No more drag-scrubbing on the picture.** The seek bar does that job.
- **Not included (could be a later change):** tapping again quickly to stack +20 s,
  +30 s like YouTube does. Each double tap is one 10 s jump in this change.

## Tests

- `flutter analyze` clean, `dart format .`, `flutter test`.
- Manual on a phone: swipe sideways on a video → next item; double tap right/left →
  ±10 s with the indicator; vertical drag left/right → brightness / volume; single tap
  still shows and hides the controls.

## Security impact

None. No change to permissions, storage, network or the manifest.
