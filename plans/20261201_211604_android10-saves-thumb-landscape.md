# Android 10 saves for other features, saved-copy thumbnail, editor landscape layout

**Status:** completed

Follows `plans/20261201_203116_editor-save-android10.md` (its "Found but not changed" list).

## Part A — Other features that save the same broken way on Android 10

### The issue

`OutputNamingService.saveBytes` (`lib/services/convert/output_naming_service.dart`) writes the new
file with a plain `File` write beside the source, e.g. `DCIM/Camera/IMG_1234_conv1.webp`. Android 10
blocks that (scoped storage), exactly like the editor bug that was fixed earlier today. Users of
`saveBytes`:

| Feature | File | Kind of file |
|---|---|---|
| Convert | `lib/providers/convert_providers.dart` | photo (jpg/png/webp) |
| Batch convert/resize | `lib/services/batch/gallery_batch_handler.dart` (2 places) | photo |
| PDF export | `lib/services/convert/pdf_export_service.dart` | PDF |
| GIF export | `lib/services/video/gif_export_service.dart` | image/gif |
| Video frame | `lib/services/video/video_frame_service.dart` | photo |

**Vault export is NOT broken on Android 10.** I checked: `VaultExportService.exportItems` already
uses `_restoreThroughGallery` (MediaStore) on Android 10+. Its `saveBytes` call is in `_exportOne`,
which runs only on Android 9 and older. So no change there.

**Found while checking, not in your list:** video **trim** (`video_trim_service.dart`) uses
`reserveOutputPath` and lets Android write the file to that plain path. It very likely fails on
Android 10 too. It needs a different fix (the Kotlin side writes the video), so I leave it out of
this plan and suggest its own plan after this one.

### The fix

1. **`OutputNamingService`** gets an optional `MediaStoreChannel` and a staging folder, the same way
   `EditorSaveService` does. `saveBytes` gets a `mimeType` argument. When the channel is there:
   - write the bytes to a temp file in the app's own cache,
   - call `publishFileTo` with the same `_conv1`-style name,
   - folder = the source's own folder if MediaStore accepts it (`RestoreTargetRules.relativePathFor`),
     else a new fallback folder `Pictures/Drishya Copies`,
   - always delete the temp file,
   - return `File(published.path)`.
   - If Kotlin answers "not supported" (Android 9 and older), keep today's plain write.
2. To avoid copying the staging code twice, move the "stage → publish → delete" steps into one small
   helper (`lib/services/media/media_store_publisher.dart`) used by both `EditorSaveService` and
   `OutputNamingService`. Behaviour of the editor save stays the same.
3. **PDFs:** MediaStore's photo list does not take a PDF. Kotlin `publishFileTo` will accept
   `application/pdf` too, but only into the **Downloads** collection, folder `Download/Drishya`.
   So on Android 10+ a PDF goes to `Download/Drishya/IMG_1234_pdf1.pdf`, not beside the first photo.
   Kotlin checks: PDF → only `Download/...` folders; photos → the current DCIM/Pictures rule. Any
   other MIME type is still refused.
4. **Wiring:** the providers that build these services pass the MediaStore channel in
   (`convert_providers.dart` and the providers for batch, PDF, GIF and video frame).
5. **Constants** (`app_constants.dart`): `outputFallbackDirectory = 'Pictures/Drishya Copies'`,
   `pdfOutputDirectory = 'Download/Drishya'`.

Honest downsides:
- On Android 11+ these features also move to MediaStore (one code path, as for the editor). A copy of
  a photo in `Download/` or a WhatsApp folder will go to `Pictures/Drishya Copies`, not beside it.
- PDFs move from "beside the photo" to `Download/Drishya` on Android 10+. I think that is better
  (PDFs are documents, and a gallery folder is a strange place for them), but it is a visible change.

## Part B — Saved copy's thumbnail shows the original colours

### The issue

The editor (`image_render_pipeline.dart`) decodes the JPEG with the `image` package. The package
keeps the photo's EXIF data on the decoded image, **including the small preview picture inside it**
(EXIF "IFD1" thumbnail, about 160×120). `encodeJpg` writes that EXIF back into the copy. So the copy
carries the *original's* little preview.

The timeline thumbnail comes from Android's `ContentResolver.loadThumbnail`. For JPEGs, Android first
uses that embedded EXIF preview if it is big enough. So the grid shows the original colours, while
the full photo (opened in the viewer) shows the edit.

Confidence: high on the cause (the facts fit, and it matches how Android builds thumbnails), but I
will confirm it in a unit test (read the saved bytes, check there is no IFD1 thumbnail) and on the phone.

### The fix

- Before encoding in the editor pipeline, remove the EXIF thumbnail (IFD1) from the image. Keep the
  rest of the EXIF (date, camera, GPS rules stay as they are today).
- Also set the EXIF **Orientation** tag to 1 ("normal") if the pipeline has already turned the pixels
  upright, so the copy is not rotated twice. I will check in a test whether this is really needed.
- Same small step for Convert's JPEG output (`format_conversion_service.dart`), since a resized or
  converted copy would show the same wrong preview.
- One shared helper in `lib/services/editor/exif_cleanup.dart` (or similar) for both.

Already-saved copies keep the wrong thumbnail. That is acceptable; they are test files.

## Part C — Cramped editor in landscape

### The issue

`ImageEditorScreen` always stacks: app bar (56) → photo (flex 3) → tool panel (flex 2) → tool bar
(76). On a phone in landscape the screen is only about 360 dp tall, so the photo gets about 140 dp and
the panel about 90 dp. Both are too small to use.

### The fix

In `image_editor_screen.dart`, when the screen is wider than tall:
- **Row** layout: photo on the left (about 60% of the width); on the right a column with the tool
  panel (fills the height) and the tool bar at its bottom (it already scrolls sideways).
- A shorter app bar (`toolbarHeight: 48`) in landscape only.
- `SafeArea` around the body, so the camera cut-out does not cover the photo or panel in landscape.
- The "Saving…" line moves to the top of the right column.
- Portrait stays exactly as it is.

## Files to change

- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/media/MediaStoreChannelHandler.kt` — PDF into Downloads
- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/media/MediaStoreWriter.kt` — Downloads collection + folder rule for PDFs
- `lib/services/media/media_store_publisher.dart` — new shared helper
- `lib/services/editor/editor_save_service.dart` — use the helper
- `lib/services/convert/output_naming_service.dart`
- `lib/services/convert/pdf_export_service.dart`, `lib/services/video/gif_export_service.dart`,
  `lib/services/video/video_frame_service.dart`, `lib/services/batch/gallery_batch_handler.dart`,
  `lib/providers/convert_providers.dart` (+ the providers that build the other services) — pass MIME type / channel
- `lib/core/constants/app_constants.dart`
- `lib/services/editor/image_render_pipeline.dart`, `lib/services/convert/format_conversion_service.dart`,
  new EXIF cleanup helper
- `lib/screens/editor/image_editor_screen.dart`
- Tests: `test/services/convert/output_naming_service_test.dart`, `test/services/editor/editor_save_service_test.dart`,
  `test/services/media/fake_media_store_channel.dart`, a new test for the EXIF helper, a widget test
  for the landscape layout
- `docs/security.md` §5 — one line: converted/exported files are written through MediaStore on Android 10+

## Security impact

No new permission, no new package, no network. Kotlin still checks folder, name and MIME type, and
now allows exactly one more type (`application/pdf`, Downloads only). Originals are only read.

## Testing

1. `flutter analyze`, `flutter test`, `dart format .`.
2. Dev build on the Redmi (Android 10): Convert, batch resize (2 photos), PDF export, GIF export,
   video frame — each file appears where expected. Save an edit → grid thumbnail shows the edit.
   Turn the phone to landscape in the editor → photo and panel both usable.
3. Stop Gradle daemons after the build. Do not change the phone's rotation settings myself.
