# Video tools (trim, frame, GIF) on Android 10: read through the content uri, write trims through MediaStore

**Status:** completed

> Implemented; see `change_log/20261202_065150_video-tools-android10.md`. Trim shortening was
> confirmed afterwards with a camera video (0:10–0:20 → 10.1 s).

## The issue

On the test phone (Android 10) the whole **Video tools** screen is unusable: it opens with
**"This clip could not be read"**. Checked today with a test clip (`DCIM/Camera/TEST_clip_540.mp4`,
made with the phone's screen recorder).

Cause, from the code:

- `VideoToolsChannelHandler.kt` opens the video **by file path** everywhere:
  - `readClipInfo`: `File(path).exists()`, `MediaMetadataRetriever.setDataSource(path)`,
    `MediaExtractor.setDataSource(path)`;
  - `grabFrame` (used by the frame tool, the frame preview and GIF export): the same;
  - `trim`: the same for reading, **and** it writes the result with `MediaMuxer(targetPath)` to a
    plain path beside the original.
- On Android 10, scoped storage blocks plain path access to shared folders such as `DCIM/Camera`
  (the same reason the PDF export failed). So the first step, reading the clip's facts, fails,
  and the screen gives up.
- Even once reading works, trim would then fail at the write, exactly like the editor save did.
- Frame and GIF already **save** through MediaStore (fixed earlier today, via
  `OutputNamingService.saveBytes`); only their **reading** is broken.

Side note, not part of this fix: the viewer could not *play* the screen-recorder test clips
("This device cannot play this video format"). The log shows the phone's hardware decoder failing
to start (`Decoder init failed: OMX.MTK.VIDEO.DECODER.AVC … start failed`). That is the player
and this particular clip, not file access. I will check playback with a real camera video if one
is recorded.

## The fix

### 1. Read the video through its `content://` uri (Kotlin)

- `VideoToolsChannelHandler` gets the app `Context` (from `MainActivity`), so it can use the
  content resolver.
- Each method takes an optional `uri` (`sourceUri` for trim). When it is given, the video is
  opened with `contentResolver.openFileDescriptor(uri, "r")` and the file descriptor is handed to
  `MediaMetadataRetriever.setDataSource(fd)` / `MediaExtractor.setDataSource(fd)`. The descriptor
  is closed when the work is done. This works on every Android version.
- Only `content://` uris are accepted; anything else is refused. Without a uri the old path code
  is used (kept for old callers and tests).

### 2. Write the trimmed clip through MediaStore on Android 10+ (Kotlin)

- `trim` gets `displayName`, `mimeType` and `relativePath` as well. On Android 10+:
  `MediaStoreWriter.insertPending(isVideo = true, …)` → `openFileDescriptor(newUri, "rw")` →
  `MediaMuxer(fd, MPEG_4)` → copy the packets as today → `finish(newUri)`. On any error the row is
  removed (`abort`), so no half clip is left.
- The folder is checked again in Kotlin (`isAllowedRelativePath(…, isVideo = true)`).
- Android 9 and older keep today's plain file write.
- It returns the written size and the new file's path.

### 3. Dart side

- `lib/services/video/video_tools_channel.dart` — `readClipInfo`, `grabFrame` and `trim` take the
  uri; `trim` also sends the name, MIME type and folder, and returns size + path.
- `lib/services/video/video_trim_service.dart` — works out the folder:
  `RestoreTargetRules.relativePathFor(sourcePath, isVideo: true, fallback:
  AppConstants.outputFallbackDirectory)` (so `DCIM/Camera` stays `DCIM/Camera`; a clip in
  `Download` goes to `Pictures/Drishya Copies`, which Android allows for videos), the MIME type
  from the extension (`video/mp4`, `video/3gpp`, `video/x-m4v`), and passes the source uri.
- `lib/services/video/video_frame_service.dart`, `lib/services/video/gif_export_service.dart` —
  pass the source uri to `grabFrame`.
- `lib/providers/video_tools_providers.dart` — clip info, frame preview (its request gets the uri),
  frame save, GIF export and trim pass `item.uri`.
- `lib/screens/video/video_tools_screen.dart` — passes `widget.item.uri` with the path.

## Files to change

- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/VideoToolsChannelHandler.kt`
- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/MainActivity.kt` — pass the context
- `lib/services/video/video_tools_channel.dart`
- `lib/services/video/video_trim_service.dart`
- `lib/services/video/video_frame_service.dart`
- `lib/services/video/gif_export_service.dart`
- `lib/providers/video_tools_providers.dart`
- `lib/screens/video/video_tools_screen.dart`
- Tests (with the existing fake channel): trim sends the uri, name, MIME type and the right folder
  (`DCIM/Camera` kept; `Download` → `Pictures/Drishya Copies`) and returns the path the platform
  reports; frame and GIF pass the uri; frame preview request equality includes the uri.
- `docs/security.md` §5 — one line: video tools read through the content uri and write trims
  through MediaStore on Android 10+.

## Security impact

Better than before: reads go through the content resolver (as the project rules ask) instead of
raw paths; trims are written through MediaStore. Kotlin accepts only `content://` uris and checks
the folder again. No new permission, package or network use. Originals are only read.

## Testing

1. `dart format`, `flutter analyze`, `flutter test`.
2. Dev debug build on the Redmi (Android 10), with the test clip in `DCIM/Camera`:
   Video tools opens (length shown) → grab a frame → `DCIM/Camera/…_frame1.jpg` →
   GIF of 2 s → `DCIM/Camera/…_gif1.gif` (or similar) → trim 1–4 s →
   `DCIM/Camera/TEST_clip_540_trim1.mp4`, about 3 s long (checked with the file's length on
   the phone).
3. Stop Gradle daemons after the build.
4. The two `TEST_*.mp4` clips (and any outputs) are test files I made; I will list them so you can
   delete them, or delete them on your word.
