# Change log: "Extract text" crash and "Scan codes" failure on Android 10

Implements plan: `plans/20261211_114835_ocr-crash-and-code-scan-android10.md`

## What was wrong

- **"Extract text" crashed the app.** Tesseract was given the photo's file
  path. On Android 10 the app may not open another app's photo by path, so the
  plugin threw on a native background thread and Android killed the app.
- **"Scan codes" failed on clear QR codes** for the same reason: the Kotlin
  barcode reader opened `File(path)`, which Android 10 refuses.

## What changed

### Native (Kotlin)

- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/ImageToolsChannelHandler.kt`
  - New method `stageImageAsPng(uri, maxSide)`. It checks the link with
    `IncomingUriRules`, opens the picture through `ContentResolver`, decodes it
    (`ImageDecoder` on API 28+, `BitmapFactory` plus EXIF rotation below),
    scales it to at most `maxSide`, and writes an upright PNG to
    `cacheDir/tool_input/` under a random name picked natively. It writes to a
    `.part` file first, then renames. Every failure comes back as an error code
    (`refused`, `unreadable`, `decode_failed`, `too_large`), never a crash.
  - Copies older than 10 minutes in that folder are deleted before each new
    copy (leftovers from an app kill).
  - The handler now takes a `Context`.
- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/MainActivity.kt`: passes
  `applicationContext` to the handler.

### Dart

- `lib/services/convert/image_codec_channel.dart`: new `stageAsPng({uri, maxSide})`.
- `lib/services/media/tool_image_stager.dart` (new): `ToolImageStager` with
  `stage`, `release` and `useCopy`. It never copies vault items, videos or items
  without a link, and `release` deletes only PNGs inside `tool_input`.
- `lib/core/constants/app_constants.dart`: `toolStagingMaxSide = 2560` and
  `toolStagingFolderName = 'tool_input'`.
- `lib/providers/media_providers.dart`: `toolImageStagerProvider`.
- `lib/providers/scan_providers.dart`: `ImageScanController.scan` now takes a
  `MediaItem?`, scans a working copy, and deletes it afterwards.
- `lib/providers/ocr_providers.dart`: `OcrController.read` now takes a
  `MediaItem?`, reads a working copy, and deletes it afterwards.
- `lib/screens/scan/image_scan_screen.dart`,
  `lib/screens/ocr/extracted_text_screen.dart`: pass the item, not its path.

### Tests

- `test/services/media/tool_image_stager_test.dart` (new, 12 tests).
- `test/helpers/fake_tool_staging.dart` (new): a fake staging channel and a test
  photo shared by the tests.
- `test/providers/ocr_providers_test.dart`: now uses items. New tests check that
  the engine gets the copy (never the original path), that the copy is deleted
  even when the engine fails, and that a picture that cannot be copied never
  reaches the engine.
- `test/providers/scan_providers_test.dart`: the same checks for the scanner.

### Docs

- `docs/architecture.md`: the `imagetools` and `barcode` channel rows.
- `docs/security.md`: a new "Working copies for the code scanner and OCR" entry
  in §5, and a vault note in §20.6.

## Small differences from the plan

- The plan said `ToolImageStager` would sweep leftovers. The sweep is done on
  the native side instead, inside `stageImageAsPng`, because the folder is
  picked there. Same effect.
- `toolImageStagerProvider` makes its own `ImageCodecChannel()` instead of
  reading `imageCodecChannelProvider`, to avoid an import cycle with the
  convert providers. The channel holds no state.
- A shared test helper (`test/helpers/fake_tool_staging.dart`) was added; it
  was not listed in the plan.

## Checks

- `dart format`: no changes. `flutter analyze`: no issues.
- `flutter test`: all 2,801 tests pass (18 new).
- On an Android 10 test phone with the dev build:
  - "Scan codes" on a Wi-Fi QR picture now finds the code (it said "could not
    be scanned" before).
  - "Extract text" on a camera photo returns the text (181 words). The app did
    not crash (it crashed before).
  - On a broken image file, both tools show their normal error message, with
    no crash.
  - The `tool_input` cache folder was empty after each run.
- Not checked: Android 11 or newer (no such device was attached). Those
  versions are covered by the unit tests only.
