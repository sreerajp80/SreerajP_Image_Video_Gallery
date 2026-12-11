# Change log: tester report fixes

**Plan:** `plans/20261211_133422_tester-report-fixes.md`

Fixes the 5 medium bugs (M3 to M7) and the small issues (S1 to S7) from the tester report.

## Medium bugs

- **M3 Fast swipes.**
  - Problem: the zoom widget saw each touch event first, so a fast flick never reached the page view.
  - Fix: while the photo is not zoomed in, `lib/widgets/viewer/interactive_image_view.dart` raises the zoom widget's start distance. The page view now wins every horizontal swipe. Pinch still works, and pan works once zoomed.
  - Test: a new viewer test sends a one-jump flick. It fails on the old code and passes on the new.
- **M4 Crop shape lost after rotate.**
  - `CropTransformService.rotateRectQuarter` turns the crop box together with the photo.
  - The editor reshapes the box against the turned size, and the render pipeline enforces the ratio on the real pixels.
  - The editor now uses the upright size of sideways photos (`MediaItem.uprightWidth/uprightHeight`).
- **M5 "Looks the same" grouped different pictures.**
  - The thresholds are tighter: pHash 6 (was 10), dHash 10 (was 16).
  - Groups are now cliques: every pair in a group must match, so A~B~C chains no longer join. Union-find was removed.
  - Screenshots are left out of the similar pass (`ScreenshotRules`).
  - "Could be freed" counts exact copies only.
  - Similar groups show a warning line.
- **M6 Landscape grid.**
  - `GridColumnRules` widens the column count by the screen's width factor, up to 12 columns.
  - `GridViewportReporter` (on the home shell) reports that factor into `gridWidthFactorProvider`.
  - The timeline, memories and album grids read `effectiveGridColumnCountProvider`. Search, vault and folders use the rule directly.
- **M7 Malayalam tab label.** `tabFolders` is now "ഫോൾഡർ".

## Small issues

- **S1 Editor.**
  - After "Save copy", the saved session is remembered (`editorSavedSessionProvider`), so leaving no longer warns.
  - JPEG saves are now encoded by Android (`encodeJpeg` on the `imagetools` channel), and Dart adds the kept EXIF.
  - If that fails, the save falls back to the old Dart encoder.
- **S2 Privacy Scrubber.**
  - A "saved" message now shows: the sheet has its own messenger.
  - The cleaned copy is saved next to the original (`Pictures/Drishya Edits` as a fallback). On Android 9 and older it is written beside the file.
  - The audit text joins only the kinds it found, so there are no double spaces.
  - The tabs scroll, and their labels are shorter.
- **S3 Delete.**
  - The delete choice sheet is the only question.
  - With "Ask before deleting" off, Delete moves the item to the trash at once and offers Undo.
  - After a trash move, the viewer shows the next photo.
  - The editor refuses a trashed item and shows a message.
- **S4 Folders.**
  - The storage root shows as "Internal storage" or "SD card" instead of "0".
  - Folders with the same name get " · parent path" added, so they can be told apart.
- **S5 Photo dates.**
  - New column `media_items.exif_date_taken` (schema v11, with a migration). NULL means not read yet, and 0 means the photo has no date inside.
  - After each scan, `ExifDateBackfillService` reads the date inside new photos, 100 at a time, through the new native `readExifDates`. It reads only the EXIF header.
  - Sorting, grouping, date filters and folder order use that date first (`DatabaseConstants.effectiveDateSql`, `MediaItem.effectiveDate`).
  - A changed file is read again, because the scan clears the column.
  - When the viewer parses EXIF, it also stores the date.
- **S6 Trim preview.** New `TrimPreviewRow` shows the frames at the start and the end of the cut, rounded to 0.5 s, and keeps the last frame shown while the next one loads.
- **S7 Duplicate button.** The toolbar Privacy Scrubber button is removed; the menu item stays.

## Text (ARB)

- New keys:
  - `bodyCleanerSimilarWarning`
  - `labelFolderInternalStorage`
  - `labelFolderSdCard`
  - `bodyEditorOpenTrashed`
- Changed keys:
  - `bodyPrivacyAuditSensitiveDetails` now takes one `{details}` placeholder.
  - `labelPrivacyTabStripper` (en)
  - `labelPrivacyTabGeofence` (en, ml)
  - `tabFolders` (ml)
- Removed keys: `titleViewerTrashConfirm` and `bodyViewerTrashConfirm`.
- **Needs owner review (Sanskrit):** the four new `sa` strings above.

## Changes from the plan

- **Grid:** uses one width-factor provider plus a reporter widget instead of a provider family. This is simpler, and every grid reads the same value.
- **Malayalam geofence tab label:** also shortened, because it was cut off like the English one.
- **Trashed items:** the screen where a trashed item offered "Edit" was not found, so guards were added instead.
- **Constant removed:** `privacyExportDirectoryName` is no longer used.

## Docs

- `docs/architecture.md`:
  - The `imagetools` channel row lists `encodeJpeg` and `readExifDates`.
  - The "Ask before deleting" row describes the one-question delete.

## Checks

- `dart format .`: clean.
- `flutter analyze`: no issues.
- `flutter test`: all tests passed (2,840, plus the new flick test).
- New tests:
  - grid column rules
  - inside-date DAO behaviour and migration
  - backfill service
  - trim preview
  - fast flick
  - crop after rotate
  - clique grouping
  - one-question delete
  - folder labels
  - scrubber save folder
- No Gradle build was run, so the Kotlin changes (`encodeJpeg`, `readExifDates`) are not compiled yet.

## To check on a phone

1. Flick quickly between photos.
2. Crop to Square, rotate, save, and check that the file is square.
3. Run the duplicate scan on screenshots.
4. Check the grid in landscape.
5. Check the Malayalam tabs.
6. Save a copy, then leave the editor: there should be no warning. Check the save time for a large JPEG.
7. Run the scrubber: check for the saved message and the folder.
8. Delete with the switch on and off.
9. Check the folder names.
10. Copy an old photo: after the scan it should move to its real date.
11. Check the trim preview frames.
