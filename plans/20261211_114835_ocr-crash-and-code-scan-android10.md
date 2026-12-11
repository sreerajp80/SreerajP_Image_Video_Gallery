# Fix: "Extract text" crashes the app, and "Scan codes" fails, on Android 10

**Status:** completed

## The issue

Found while testing on a real Android 10 phone (Redmi 9A, 32-bit).

1. **"Extract text" crashes the whole app.** The OCR screen gives the photo's
   file path (`MediaItem.path`) to the Tesseract plugin. On Android 10 (API 29),
   scoped storage stops an app from opening another app's photo by path. The
   plugin's background `AsyncTask` throws `RuntimeException: Failed to read image
   file` from `TessBaseAPI.setImage`. Nothing catches it on that Java thread,
   so Android kills the app. A `try/catch` in Dart cannot help: the error never
   reaches Dart. This breaks hard rule 5 (never crash on bad input).
   The same crash can happen on any Android version if the file is damaged or in
   a format Tesseract's image reader (Leptonica) cannot open, such as HEIC.
2. **"Scan codes" says "This picture could not be scanned"** on a clear QR code.
   `BarcodeChannelHandler.decodeImageFile` opens `File(path)`. On Android 10
   `canRead()` is false, so it returns `unreadable`.

Both features get the picture the same wrong way: by raw file path. Other
features (Editor, Convert, EXIF, viewer) read through MediaStore by `content://`
URI, and they work.

## The fix

Make one small, shared step: **"make a working copy for a tool"**.

1. A new native method `stageImageAsPng` on the existing image tools channel:
   - Takes the item's `content://` URI and a longest-side limit.
   - Checks the URI with the existing `IncomingUriRules.isAllowed` (same rule as
     `readBytes`), so it never opens a path or URI it should not.
   - Opens the picture through `ContentResolver` (allowed on every Android
     version), decodes it with Android's own decoder (`ImageDecoder` on API 28+,
     `BitmapFactory` below), scaled down so the longest side is at most the limit,
     and turned upright using its EXIF orientation.
   - Writes it as a PNG into an app-private cache folder (`cacheDir/tool_input/`)
     with a random name **chosen on the native side** (Dart never sends a write
     path). Returns the path.
   - Any failure (cannot open, cannot decode, out of memory) comes back as an
     error code, never a crash.
2. A new Dart service `ToolImageStager` (`lib/services/media/`) wraps this:
   `stage(MediaItem)` returns the copy's path or null, and `release(path)`
   deletes it. Before each stage it also deletes old leftovers in that folder
   (for example from an app kill), so copies of private photos never pile up.
3. The scan and OCR controllers take the `MediaItem` instead of a path. Each one
   stages a copy, runs the tool on the copy, and deletes the copy in `finally`.
   - Staging fails → scan shows its existing "could not be scanned" message;
     OCR shows its existing "unreadable image" message. No new strings.
4. The Kotlin barcode code and the Tesseract call stay as they are. They now
   always get a readable PNG that Android itself already decoded, which also
   removes the crash for damaged files and HEIC photos.

New constant: `AppConstants.toolStagingMaxSide = 2560`. This is big enough for
small text in OCR and more than the barcode reader needs (it scales to 2000
anyway). It keeps memory near 35 MB on a low-end 32-bit phone.

### Other options I looked at (not chosen)

- **Add `android:requestLegacyExternalStorage="true"`.** One line, and it fixes
  path reads on Android 10 only. Rejected: it goes against hard rule 3 (scoped
  storage only), and it does not fix the crash on damaged or HEIC files.
- **Read bytes in Dart (`readOriginalBytes`) and write them to a temp file.**
  It fixes Android 10, but Tesseract would still crash on a file Leptonica
  cannot read. It also moves up to 32 MB through the channel into Dart memory.

## Files to change

| File | Change |
|------|--------|
| `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/ImageToolsChannelHandler.kt` | Add `stageImageAsPng`; take a `Context` for `ContentResolver` and `cacheDir` |
| `android/app/src/main/kotlin/in/sreerajp/imgvidgal/MainActivity.kt` | Pass the application context to `ImageToolsChannelHandler` |
| `lib/core/constants/app_constants.dart` | Add `toolStagingMaxSide` and the staging folder name |
| `lib/services/convert/image_codec_channel.dart` | Add `stageAsPng({uri, maxSide})` |
| `lib/services/media/tool_image_stager.dart` (new) | `ToolImageStager`: stage, release, sweep leftovers |
| `lib/providers/media_providers.dart` | `toolImageStagerProvider` |
| `lib/providers/scan_providers.dart` | `ImageScanController.scan(MediaItem?)` stages, scans, releases |
| `lib/providers/ocr_providers.dart` | `OcrController.read(MediaItem?)` stages, reads, releases |
| `lib/screens/scan/image_scan_screen.dart` | Pass the item, not `item.path` |
| `lib/screens/ocr/extracted_text_screen.dart` | Pass the item, not `item.path` |
| `test/services/media/tool_image_stager_test.dart` (new) | Stage OK, channel error → null, release deletes, leftovers swept |
| `test/providers/scan_providers_test.dart` | Copy is used, then deleted; staging failure → failed outcome |
| `test/providers/ocr_providers_test.dart` | Same for OCR, including when the engine throws |
| `docs/architecture.md` | Describe the tool working-copy step |
| `docs/security.md` | Temporary decoded copies: where they live, when they are deleted, never logged |

Also `plans/` (this file) and a new `change_log/` entry after the work.

No new package, permission, or string. The guidelines submodule is not touched.

## Security impact

The change touches storage and a platform folder. It adds short-lived, decoded
copies of user photos in the app's **private** cache folder, which other apps
cannot read and which is not backed up (`allowBackup="false"`). Each copy is
deleted right after the tool finishes, and leftovers are swept on the next use.
The write path is picked natively; the input URI goes through
`IncomingUriRules`. Nothing about the photo or its text is logged. Vault items
stay unsupported, as before (they never get a plaintext copy on disk).

## How it will be checked

1. `dart format`, `flutter analyze` (zero issues), `flutter test` (all pass).
2. On the Android 10 phone, with the dev build:
   - "Scan codes" on `drishya_test_qr.png` finds the Wi-Fi code.
   - "Extract text" on a camera photo shows text and the app does not crash.
   - "Extract text" on `drishya_test_broken.jpg` (via direct link to the
     screen, if the menu allows) shows the error message, no crash.
   - `tool_input/` in the app cache is empty afterwards.
3. Stop the Gradle daemons after the build.

Not covered: no Android 11+ phone is attached, so newer versions are only
covered by the unit tests.
