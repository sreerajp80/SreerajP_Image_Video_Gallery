# Video playback fails on some phones: fall back to the platform-view player

**Status:** completed

## The issue

On the test phone (Xiaomi, MediaTek, Android 10) **no video plays**. The viewer shows "This
device cannot play this video format", for screen recordings and for a normal 1080p H.264
camera video alike. Other video work on the same clips succeeds (Video tools reads, previews,
grabs frames, makes GIFs and trims), so the file and its format are fine.

Cause, from the phone's log while opening the camera video:

1. `video_player` (media3 ExoPlayer, `video_player_android` 2.13.0) draws the video into a Flutter
   texture. With Flutter's Impeller renderer that texture is an **`ImageReader`** surface
   (`ImageReader-…` in the log).
2. The MediaTek hardware decoder (`OMX.MTK.VIDEO.DECODER.AVC`) cannot set up its output buffers
   on that surface: `setting nBufferCountActual to 14 … 11 failed: -22`, then
   `Failed to allocate buffers after transitioning to IDLE state`.
3. `MediaCodec.start` fails (`DecoderInitializationException … start failed`), the player reports
   an error, and the app maps it to "cannot play this video format"
   (`VideoPlaybackController.initialize`, `lib/providers/viewer_providers.dart`).

So the problem is the **kind of surface** the decoder is asked to draw into, not the video.
The vault's video viewer (`lib/screens/vault/vault_viewer_screen.dart`) uses the same texture
player, so it very likely fails on this phone too.

## Options considered

- **A. Platform-view player as a fallback (recommended).** `video_player` 2.14 has
  `viewType: VideoViewType.platformView`: the decoder draws straight into an Android `SurfaceView`,
  with no `ImageReader` in between. The package marks it "not currently recommended on Android"
  because of an open Flutter issue (#164899): on some devices a platform-view video can stay drawn
  on top of other UI after its page scrolls out of view, until the player is disposed. Our viewer
  already disposes each player as soon as its page leaves (`autoDispose` per item), which limits
  this. Using it **only when the normal player fails** keeps every other phone exactly as today.
- **B. Turn Impeller off for the whole app** (manifest `EnableImpeller=false`). Would bring back the
  older texture path, but changes how every screen is drawn on every phone, and Flutter is phasing
  the old renderer out. Rejected.
- **C. Platform view always.** Simpler, but exposes every phone to issue #164899. Rejected.

## The fix (option A)

1. **New service** `lib/services/media/video_controller_opener.dart` (service layer; it only
   creates and initializes `VideoPlayerController`s, no UI):
   - `open(source)` tries the normal texture player first. If `initialize()` fails, it disposes
     that controller and tries **once** more with `VideoViewType.platformView`.
   - If the platform-view try works, it remembers that for the rest of the app run (in memory
     only), so later videos go straight to the platform view and do not pay a failed start first.
   - If both fail, the error goes up as today ("cannot play" message).
   - Logs through `AppLogger` which path was used, with no file names or paths.
2. **`VideoPlaybackController.initialize`** (`lib/providers/viewer_providers.dart`) uses the opener
   (content uri).
3. **Vault viewer** (`lib/screens/vault/vault_viewer_screen.dart`) uses the opener (file in the
   app's private folder) — the screen keeps only its UI logic.
4. **Provider** for the opener so both share the "remembered" choice
   (`lib/providers/viewer_providers.dart`).
5. `VideoPlayer(controller)` already picks the right widget for either view type, so the player
   widgets do not change.

## Files to change

- `lib/services/media/video_controller_opener.dart` — new
- `lib/providers/viewer_providers.dart`
- `lib/screens/vault/vault_viewer_screen.dart`
- `test/services/media/video_controller_opener_test.dart` — new: texture works → texture used;
  texture fails → platform view tried and remembered; both fail → error; the failed controller is
  always disposed. (The opener takes a small factory so tests use fake controllers.)
- `docs/known_gaps.md` or `docs/architecture.md` — one note on the fallback and issue #164899.

## Security impact

None. No new permission, package or network use. The vault still plays only its decrypted
working file from app-private storage.

## Testing

1. `dart format`, `flutter analyze`, `flutter test`.
2. Dev debug build on the test phone (Android 10, MediaTek):
   - The camera video plays in the viewer (picture moves, sound, seek, pause).
   - Swipe from the video to a photo and back while playing; open the ⋮ menu; go back to the
     timeline — check that **no video picture stays on top** of other screens (issue #164899).
   - Rotate the phone while playing.
   - A video in the vault plays.
3. Stop Gradle daemons after the build.
4. On the second test phone (newer Android), only if you agree: a video still plays through the
   normal texture path (nothing should change there). The unit tests also cover that path.
