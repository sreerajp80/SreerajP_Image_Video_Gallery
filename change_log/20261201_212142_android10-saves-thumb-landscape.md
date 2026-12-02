# Android 10 saves for other features, saved-copy thumbnail, editor landscape layout

Implements plan: `plans/20261201_211604_android10-saves-thumb-landscape.md`

## Part A — Convert, batch, PDF, GIF and video frame save on Android 10

- `android/.../media/MediaStoreWriter.kt` — new `insertPendingDownload` (Downloads collection) and
  `isAllowedDownloadPath` (`Download/...` only). The folder checks now share one private helper.
- `android/.../media/MediaStoreChannelHandler.kt` — `publishFileTo` also takes `application/pdf`,
  but only into a `Download/...` folder, through the Downloads collection. Photos keep the
  DCIM/Pictures rule. Every other type is still refused.
- `lib/services/media/media_store_publisher.dart` — new. Stage → `publishFileTo` → always delete the
  staged file. Used by the editor and the output naming service.
- `lib/services/editor/editor_save_service.dart` — uses the helper. Same behaviour as before.
- `lib/services/convert/output_naming_service.dart` — optional MediaStore channel and staging root.
  `saveBytes` publishes through MediaStore when the channel is there; falls back to the plain write
  on Android 9 and older. New `mimeTypeFor` and `targetFolderFor`.
- `lib/providers/convert_providers.dart` — `outputNamingServiceProvider` gets the channel. PDF, GIF
  and video frame already used this provider.
- `lib/providers/batch_providers.dart` — the batch handler now gets the provider's naming service
  (before, it built its own default one).
- `lib/core/constants/app_constants.dart` — `outputFallbackDirectory = 'Pictures/Drishya Copies'`,
  `pdfOutputDirectory = 'Download/Drishya'`.
- Vault export: not changed. It already uses MediaStore on Android 10+.

**One change from the plan:** the plan said `saveBytes` would get a `mimeType` argument. Instead the
MIME type comes from the extension the callers already pass (`mimeTypeFor`). Same result, and no
caller had to change. An unknown extension (e.g. the vault's Android 9 video path) keeps the old write.

## Part B — Saved copy's thumbnail

- `lib/services/editor/exif_cleanup.dart` — new `removeEmbeddedThumbnail`: drops the EXIF preview
  (IFD1 and its bytes) and keeps the rest of the EXIF.
- `lib/services/editor/image_render_pipeline.dart` (`encode`) and
  `lib/services/convert/format_conversion_service.dart` (`encode`) call it before encoding.

Checked in the `image` 4.13.1 source: the decoder keeps the IFD1 preview bytes (`thumbnailData`) and
the encoder writes them back. That confirms the cause.

**One change from the plan:** no Orientation step. The same source shows the JPEG decoder already
turns the pixels upright and clears the Orientation tag, so there was nothing to fix.

## Part C — Editor landscape layout

- `lib/screens/editor/image_editor_screen.dart` — when wider than tall: photo on the left (3/5),
  tool panel and tool bar on the right (2/5), "Saving…" at the top of the right side, app bar 48 dp.
  `SafeArea` (sides and bottom) around the body. Portrait layout unchanged.
- Note: switching orientation rebuilds the preview, so a pinch zoom resets on rotation.

## Docs

- `docs/security.md` §5 — one bullet for converted and exported files, including the PDF rule.

## Tests

- `test/services/convert/output_naming_service_test.dart` — MediaStore path: camera folder, video in
  `Movies` → copies folder, PDF → `Download/Drishya`, refused publish → `OutputSaveException` with no
  staged file left, Android 9 fallback; `mimeTypeFor`.
- `test/services/editor/exif_cleanup_test.dart` — new: control (the test JPEG really has a preview),
  the helper removes it and keeps `Make`, and a pipeline-encoded copy has no preview.
- `dart format`: 3 files reformatted. `flutter analyze`: no issues. `flutter test`: all 2689 pass.
- **Not done:** no widget test for the landscape layout. The editor screen has no widget test yet and
  needs many providers faked; check it on the phone instead.
- **Not done yet:** Kotlin is not compiled (no Gradle build in this change) and nothing was checked
  on the Android 10 phone. Both are the next step.

## Checked on the test phone (Redmi, Android 10), dev debug build

The `flutter build apk --flavor dev --debug` build passed, so the Kotlin changes compile. Gradle
daemons were stopped afterwards (2 leftover daemon processes were ended).

| Test | Result |
|---|---|
| Convert (JPEG, original size) of a camera photo | **Pass**: `DCIM/Camera/IMG_20261201_205027_conv1.jpg`, 937 KB |
| Editor, Mono filter, Save copy | **Pass**: `DCIM/Camera/IMG_20261201_205027_edit1.jpg` |
| Saved copy's thumbnail in the timeline | **Pass**: shows black and white (after pull-to-refresh) |
| Batch convert of 2 photos | **Pass**: `..._edit1_conv1.jpg` and `..._conv1_conv1.jpg`, "2 files done" |
| PDF export of 2 photos | **Fail**: "The PDF could not be created". See below. |
| Editor in landscape | Not checked: needs the phone turned by hand |
| GIF export, video frame | Not checked: no video on the phone |

**Why the PDF fails (a separate bug, older than this change):** `PdfExportService._preparePage`
reads each photo with `File(path).readAsBytes()`. Android 10 blocks plain path reads of shared
folders, so every page is skipped and the export ends before the save step (the staging folder was
not touched). Convert and the editor work because they read through MediaStore
(`readOriginalBytes`). Needs its own plan: read the pages through MediaStore.

**Update 21:56:** after the read fix (`change_log/20261201_215637_pdf-export-read-mediastore.md`),
the PDF save path of this change is confirmed on the phone: PDFs land in `Download/Drishya`.

## Found but not changed

- Video trim very likely fails on Android 10 too: Android writes the trimmed video to a plain path
  from `reserveOutputPath`. Needs its own plan (the Kotlin side does the write).
- Copies saved before this change keep the wrong thumbnail.
- New files only appear in the timeline after a pull-to-refresh.
- After "Save copy" works, the editor still says "Your edits have not been saved" when you leave.
- Filter tap (reported by the user during the phone test): a filter takes a few seconds to show,
  with no sign that it is working. Tapping another filter meanwhile makes the earlier result
  appear late. Needs its own plan. Measured on the Redmi with timed screenshots: the filter tile
  is highlighted at once, but the photo changes 1–2 s later, with no busy sign
  (`image_editor_screen.dart` never shows `preview.isLoading`). A render already running cannot be
  stopped, so a second tap waits for the first render and then its own.
