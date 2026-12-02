# Video tools work on Android 10: read by content uri, write trims through MediaStore

Implements plan: `plans/20261201_221040_video-tools-android10.md`

## What changed

### Kotlin

- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/MainActivity.kt` — passes the application
  context to `VideoToolsChannelHandler`.
- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/VideoToolsChannelHandler.kt`
  - New `ClipSource`: a clip is opened through its `content://` uri
    (`contentResolver.openFileDescriptor(uri, "r")` → `setDataSource(fd)`) when Dart sends one,
    else by path as before. Each reader gets its own descriptor; all are closed after the call.
    Any uri that is not `content://` is refused.
  - `readClipInfo`, `grabFrame` and `trim` use it (keys `uri` / `sourceUri`).
  - `trim` now returns a map `{bytes, path, uri}`. On Android 10+, with a `displayName` and
    `relativePath`, it inserts a pending MediaStore video, muxes into its file descriptor
    (`MediaMuxer(fd, MPEG_4)`), then makes it visible; any failure removes the row. The folder
    (`isAllowedRelativePath(…, isVideo = true)`), name and `video/*` type are checked again.
    Android 9 and older write to `targetPath` as before.
  - The packet copy moved into a shared `copyRange` helper (same logic as before).

### Dart

- `lib/services/video/video_tools_channel.dart` — `readClipInfo` and `grabFrame` take an optional
  `uri`; `trim` takes `sourceUri`, `displayName`, `mimeType`, `relativePath` and returns a new
  `TrimOutput {bytes, path}`. Only `content://` uris are sent.
- `lib/services/video/video_trim_service.dart` — passes the source uri; works out the folder
  (`targetFolderFor`: the clip's own folder, else `Pictures/Drishya Copies`), the name and the
  MIME type (`mimeTypeFor`); the result path is the one Android reports.
- `lib/services/video/video_frame_service.dart`, `lib/services/video/gif_export_service.dart` —
  optional `sourceUri` passed to `grabFrame`.
- `lib/providers/video_tools_providers.dart` — clip info, frame preview (`FramePreviewRequest`
  now has `uri`, part of its equality), frame save, GIF export and trim pass the uri.
- `lib/screens/video/video_tools_screen.dart` — passes `widget.item.uri`.
- `docs/security.md` §5 — one bullet on how video tools read and write.

The vault's video preview still calls `grabFrame` with a path only: its working file is in the
app's private folder, where path reads work.

## Tests

- `test/services/video/fake_video_tools_channel.dart` — records uris and the trim's name, type and
  folder; `mediaStoreMode` acts like Android 10+.
- `test/services/video/video_trim_service_test.dart` — a camera clip on Android 10+ goes to
  `DCIM/Camera` as `VID_1_trim1.mp4` (`video/mp4`) with its uri, and the result path is the
  platform's; a `.3gp` clip in `Download` goes to `Pictures/Drishya Copies` as `video/3gpp`.
- `test/services/video/video_frame_service_test.dart` — the preview passes the uri.
- `test/services/video/gif_export_service_test.dart` — every frame is read through the uri.
- `flutter analyze`: no issues. `flutter test`: all 2712 pass.

## Checked on the test phone (Android 10), dev debug build

Gradle daemons stopped after the build. Test clip: a 4.3 s screen recording in `DCIM/Camera`.

| Test | Before | After |
|---|---|---|
| Open Video tools | "This clip could not be read" | **Pass**: length 0:04 and a frame preview |
| Save a frame | — | **Pass**: `DCIM/Camera/TEST_screenrecord_frame1.jpg` |
| GIF, 5 fps, whole clip | — | **Pass**: `DCIM/Camera/TEST_screenrecord_gif1.gif`, 820 KB |
| Trim 0:01–0:04 | — | **Pass (write)**: `DCIM/Camera/TEST_screenrecord_trim1.mp4`, a new valid MP4 |

The trimmed clip is still 4.29 s long: a screen recording of a still screen has only one key
frame, at 0:00, and a lossless cut can only start on a key frame (the screen says so).

**Follow-up with a real camera video** (1080p, 61 s, 132 MB, phone held in landscape): Video
tools opened, the frame preview showed, and a trim of 0:10–0:20 saved
`DCIM/Camera/VID_…_trim1.mp4` in about 3 s: **10.1 s long, 21.7 MB** (length read from the file's
MP4 header). The original kept its size and date. Trim shortening is confirmed.

## Found but not changed

- **Video playback is broken on the test phone**, for the camera video too: the viewer shows
  "This device cannot play this video format". The log shows the player's hardware decoder
  failing to start (`DecoderInitializationException … OMX.MTK.VIDEO.DECODER.AVC … start failed`)
  for a plain 1080p H.264 camera clip. Not a file-access problem (the player opens the content
  uri, and Video tools reads the same clip fine). Needs its own investigation and plan.
- The build step updates `lib/core/version/app_version.g.dart` and `build_date.g.dart` (version
  2.8.3+41). That is the project's own build behaviour, not part of this change.
- Test files on the phone made during this work: `TEST_screenrecord.mp4`, `TEST_clip_540.mp4`,
  `TEST_screenrecord_frame1.jpg`, `TEST_screenrecord_gif1.gif`, `TEST_screenrecord_trim1.mp4`
  (all in `DCIM/Camera`).
