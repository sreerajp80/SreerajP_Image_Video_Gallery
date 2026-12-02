# Video playback: fall back to the platform-view player when the normal one cannot start

Implements plan: `plans/20261202_070646_video-playback-fallback.md`

## What changed

- `lib/services/media/video_controller_opener.dart` — new service `VideoControllerOpener`:
  - `open(VideoSource)` tries the normal texture player; if `initialize()` fails, it disposes it
    and tries once with `VideoViewType.platformView`.
  - If the platform view works, it is used straight away for the rest of the app run.
  - If both fail, the last error is thrown and every failed controller has been disposed.
  - `openFile(path)` for files in the app's own folder (the vault).
  - Logs only which path was used, never a file name or path.
  - `VideoSource` (content uri or file) and a `VideoControllerFactory` so tests can use fakes.
- `lib/providers/viewer_providers.dart` — new `videoControllerOpenerProvider` (shared, not
  auto-disposed, so the choice is remembered); `VideoPlaybackController` opens its clip through
  it (optional `opener` argument; the provider passes the shared one).
- `lib/screens/vault/vault_viewer_screen.dart` — opens the decrypted working file through the
  opener; if no player can start, it shreds the working file at once and shows the existing
  "missing" message (before, an exception here went to the generic catch).
- `docs/architecture.md` §20 — a "Video surface" decision row, with issue #164899.

**One change from the plan:** the opener got an `openFile(path)` helper so the vault screen does not
import a service (layer rule G46, checked by `test/tool/layer_imports_test.dart`).

## Tests

- `test/services/media/video_controller_opener_test.dart` — new: a working texture player is used
  as it is; a failing one falls back to the platform view and is disposed; once needed, the
  platform view is used first; a clip that plays neither way fails, both disposed, nothing
  remembered; `openFile` passes a file source.
- `flutter analyze`: no issues. `flutter test`: all pass (2717 before the last test-only lint fix;
  the related tests re-run after it).

## Checked on the test phone (MediaTek, Android 10), dev debug build

Gradle daemons stopped after the build. Test video: a 1080p, 61 s camera clip.

| Test | Before | After |
|---|---|---|
| Open the camera video | "This device cannot play this video format" | **Plays** (position moves, controls work) |
| Log | Decoder `start failed` on the `ImageReader` surface | Same failure on the texture try, then `Using hybrid composition for platform view` |
| ⋮ menu over the playing video | — | Drawn properly over the video |
| Swipe from the playing video to the next clip | — | The new clip shows; no old picture left behind |
| Back to the timeline while a video plays | — | Clean; no video picture stuck on top |

Not checked: a video in the vault (needs the vault unlocked by the owner), and a phone where the
normal player works (the texture path there is unchanged and covered by the unit tests).

## Found but not changed

- In the video viewer a sideways drag seeks inside the clip (the app's own gesture), so moving to
  the next item is only possible from places the gesture does not cover. This is how it worked
  before; noted because it surprised me while testing.
