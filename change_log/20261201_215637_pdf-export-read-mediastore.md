# PDF export reads the photos through MediaStore

Implements plan: `plans/20261201_214904_pdf-export-read-mediastore.md`

## What changed

- `lib/services/convert/pdf_export_service.dart`
  - `export` takes `items: List<MediaItem>` (page order) instead of `imagePaths`.
  - New required constructor argument `readPage` (`PdfPageReader`): reads one item's bytes. In the
    app it is `MediaRepository.readOriginalBytes`, which reads the `content://` uri.
  - The size limit (`convertMaxSourceBytes`) is checked on `item.size` before reading.
  - No more `dart:io` file reads in this service.
  - "None of the chosen photos could be read" now throws `PdfNothingReadableException`.
- `lib/models/convert/pdf_export_failure.dart` — new; holds `PdfNothingReadableException`, so the
  screen can use it without importing a service (G46). Re-exported from the service.
- `lib/providers/convert_providers.dart` — `pdfExportServiceProvider` passes the repository's
  reader; `PdfExportController.export` takes items.
- `lib/screens/convert/pdf_export_screen.dart` — passes the selected items; shows the new message
  for `PdfNothingReadableException`, the old general one for anything else.
- `lib/services/batch/gallery_batch_handler.dart` — "Make a PDF" passes the selected photos.
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` — `errorPdfNothingReadable`
  (+ generated files). The Malayalam and Sanskrit texts are my translations; please check them.

**One change from the plan:** the exception lives in `lib/models/convert/` instead of the service
file, because of the "no screen imports a service" rule (G46, enforced by
`test/tool/layer_imports_test.dart`).

## Tests

- `test/services/convert/pdf_export_service_test.dart` — moved to items + a fake reader. New:
  pages are read through the reader in page order; an item over the size limit is skipped without
  being read; nothing readable → `PdfNothingReadableException`.
- `flutter analyze`: no issues. `flutter test`: all 2698 pass.

## Checked on the test phone (Redmi, Android 10), dev debug build

Gradle daemons stopped after the build.

| Test | Result |
|---|---|
| PDF screen, 2 photos | **Pass**: `Download/Drishya/IMG_20261201_205024_album1.pdf`, 512 KB, 2 pages, 2 images, about 20 s |
| Timeline selection → More → Make a PDF, 2 photos | **Pass**: `Download/Drishya/IMG_20261201_205014_album1.pdf`, 2 pages, 2 images, "2 files done" |

The pages were counted from the PDF's structure; I could not render them to look at.

## Found but not changed

- The batch confirmation says "2 new files will be saved beside the originals" for "Make a PDF".
  It makes one file, and on Android 10+ it goes to `Download/Drishya`. The message text should
  depend on the action.
