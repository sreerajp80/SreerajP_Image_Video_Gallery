# PDF export: read the photos through MediaStore (works on Android 10)

**Status:** completed

## The issue

On the test phone (Android 10), "Export as PDF" always fails with "The PDF could not be created".
Found during the phone test of `plans/20261201_211604_android10-saves-thumb-landscape.md`.

Cause:

- `PdfExportService._preparePage` (`lib/services/convert/pdf_export_service.dart:106`) reads each
  photo with a plain file read by path: `File(path).exists()`, `.length()`, `.readAsBytes()`.
- On Android 10, scoped storage blocks plain path reads of shared folders such as `DCIM/Camera`
  (the app has no `requestLegacyExternalStorage`). So every page is skipped, the service throws
  "None of the chosen photos could be read", and the screen shows its general "could not be
  created" message.
- Evidence: the save step's staging folder was not touched during the failed export, so it
  stopped before saving. Convert and the editor work on the same phone because they read through
  MediaStore (`MediaRepository.readOriginalBytes`, which reads the item's `content://` uri).
- The same path read is used by the batch "Make a PDF" action (`gallery_batch_handler.dart`), so
  that fails too.

A second, smaller issue: the screen shows the same general message for every failure, which hid
this cause. "None of the photos could be read" deserves its own message.

## The fix

1. **`PdfExportService.export`** takes the chosen **`MediaItem`s** (in page order) instead of file
   paths. The service gets a **page reader** in its constructor:
   `Future<Uint8List?> Function(MediaItem item, {required int maxBytes})`.
   - In the app this is `MediaRepository.readOriginalBytes` (reads the `content://` uri; works on
     every Android version).
   - In tests it is a small fake that reads a test file, so the tests stay simple.
   - The size check moves before the read: an item whose `size` is over
     `AppConstants.convertMaxSourceBytes` is skipped without reading it (same limit as today).
   - The rest (shrink, JPEG, layout, skip unreadable pages, progress) is unchanged.
   - The output name is still made from the first item's path (`IMG_..._album1.pdf`). On Android
     10+ it goes to `Download/Drishya` (from the earlier change); on 9 and older beside that photo.
2. **New exception** `PdfNothingReadableException` for "none of the chosen photos could be read".
   The PDF screen shows a new message for it: **"None of the chosen photos could be read"**
   (`errorPdfNothingReadable` in `app_en.arb`, `app_ml.arb`, `app_sa.arb`). Every other failure
   keeps the present general message.
3. **Callers:**
   - `lib/screens/convert/pdf_export_screen.dart` — passes the selected items, not their paths.
   - `lib/providers/convert_providers.dart` — `PdfExportController.export` takes items;
     `pdfExportServiceProvider` passes the repository's reader.
   - `lib/services/batch/gallery_batch_handler.dart` — passes the selected items.

## Files to change

- `lib/services/convert/pdf_export_service.dart`
- `lib/providers/convert_providers.dart`
- `lib/screens/convert/pdf_export_screen.dart`
- `lib/services/batch/gallery_batch_handler.dart`
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` (+ generated files)
- Tests:
  - `test/services/convert/pdf_export_service_test.dart` — switch to items + fake reader; add: the
    reader gets each item (not a path); an item over the size limit is skipped without being read;
    nothing readable → `PdfNothingReadableException`.
  - Any test for the batch handler or the PDF controller that calls `export` with paths (updated
    to items).

## Security impact

Better than before: reads go through MediaStore, as the project rules ask, instead of raw paths.
No new permission, package or network use. Originals are only read.

## Testing

1. `dart format`, `flutter analyze`, `flutter test`.
2. Dev debug build on the Redmi (Android 10) only: export 2 photos as PDF from the PDF screen →
   success message, file in `Download/Drishya`, opens with 2 pages (I will check the page count
   by reading the PDF from the phone). Then "Make a PDF" from a 2-photo selection in the timeline.
3. Stop Gradle daemons after the build.

## Noted, not in this plan

- On Android 10 the "is this name taken?" check (`File(path).existsSync()`) in the naming code may
  also be blocked and always say "free". It does no harm: MediaStore renames a clashing file
  itself (e.g. `..._conv1 (1).jpg`). Can be tidied later if the names look odd.
