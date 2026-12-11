# Fix the tester report (5 medium bugs, 11 small issues)

**Status:** completed

**Security impact:** Small. No new permission, package, or network use. The Privacy
Scrubber's saved copy moves from `Pictures/Gallery Transfers/` to the source photo's own
folder (same rule the Editor and Convert already use). Photo dates add one more read of
EXIF headers through the existing `ImageToolsChannelHandler` (header only, via
`ContentResolver`, no new permission). One database migration adds two columns.

The work is split into 16 parts. Each part lists the cause I found in the code, the fix,
and the files. Three parts need a choice from you first (marked **Decision**).

---

## Medium bugs

### M3. Quick swipes do not change the photo

**Cause.** Each page has an `InteractiveViewer` (for pinch zoom) inside the `PageView`.
Both join the same "gesture arena" (Flutter's contest that decides which widget owns a
finger). The inner widget sees each touch event first. A slow drag passes the page
swiper's small start distance (18 px) before the zoom widget's larger one (36 px), so the
page swiper wins. A quick flick can travel past both in one touch event, and then the zoom
widget, which looks first, wins. At normal size it has nothing to pan, so nothing happens.

**Fix.** While the photo is at normal size, give only the zoom widget a very large pan
start distance (wrap it in a `MediaQuery` whose `gestureSettings.touchSlop` is huge). The
page swiper outside keeps the normal value, so it always wins a one-finger swipe. Pinch
still works, because a pinch is accepted by the change in finger spread, not by distance
moved. Once zoomed in, the normal value comes back so panning a zoomed photo works.

Files: `lib/widgets/viewer/interactive_image_view.dart`;
test `test/widgets/viewer/interactive_image_view_test.dart` (fast fling changes page;
pinch still zooms).

How sure: fairly sure of the cause (it matches "slow works, quick fails"). It must be
checked on a real phone.

### M4. Editor loses the crop shape after rotating

**Cause.** The crop box is stored as fractions of the picture *after* rotation. When you
pick "Square", its shape is worked out from the photo's width and height before rotation,
and from `MediaItem.width/height`, which ignores the EXIF orientation flag (phone photos
are often stored sideways with a "turn me" flag). "Rotate right" then turns the picture
but keeps the same fractions, so the box is no longer square. The save step never checks
the chosen shape again.

**Fix.**
1. A helper gives the upright size (width/height swapped when orientation is 90 or 270).
2. `setAspectPreset` and `rotateQuarter` use the size after the current quarter turns.
   On rotate, the crop box is turned with the photo, then reshaped to the chosen preset.
3. Safety net in the renderer: if a preset other than "Free" is chosen, the crop box is
   reshaped to that ratio against the real pixel size just before cropping. So the saved
   file always matches the chip, even if the size data was wrong.

Files: `lib/providers/editor_providers.dart`, `lib/screens/editor/image_editor_screen.dart`,
`lib/core/domain/editor/crop_transform_service.dart` (new `rotateRectQuarter`),
`lib/services/editor/image_render_pipeline.dart`, `lib/models/media_item.dart`
(`uprightWidth/uprightHeight` getters);
tests in `test/core/domain/editor/`, `test/providers/editor_providers_test.dart`,
`test/services/editor/image_render_pipeline_test.dart` (Square + rotate saves a square).

### M5. "Looks the same" groups different pictures

**Causes.**
1. Groups are joined in a chain: if A looks like B and B looks like C, A and C land in one
   group even when they differ a lot. Twelve screenshots can chain into one group.
2. The limits are loose (10 of 64 bits for one hash, 16 of 64 for the other).
3. A screenshot of a list looks the same to an 8×8 "fingerprint" whatever the names are.
   This kind of hash cannot read text, so it cannot tell such screenshots apart.
4. The "could be freed" total adds these unsure groups as if they were sure.

**Fix.**
1. A picture joins a group only if it looks the same as *every* picture already in it
   (no chains).
2. Tighter limits: 6 and 10 bits (constants in `AppConstants`).
3. Screenshots (folder `Screenshots` or name starting `Screenshot`) are left out of
   "Looks the same". They still show under exact duplicates (same bytes).
4. The top total counts exact duplicates only. Each "Looks the same" card shows a short
   warning: "Check each picture before deleting." (new key in all three languages).

Files: `lib/services/duplicates/duplicate_group_service.dart`,
`lib/core/constants/app_constants.dart`, new `lib/core/domain/duplicates/screenshot_rules.dart`,
`lib/models/duplicate/duplicate_scan_state.dart`, `lib/widgets/cleaner/duplicate_group_card.dart`,
`lib/screens/cleaner/duplicate_cleaner_screen.dart`, three ARB files;
tests in `test/services/duplicates/duplicate_group_service_test.dart` (no chaining, screenshots
skipped), `test/models/duplicate/` (total counts exact only).

Honest limit: fewer real near-duplicates (heavy edits) will be found. That is the safer
side for a screen that offers to delete.

### M6. Landscape grid stays at 3 columns

**Cause.** The column count is one saved number, used for every screen shape.

**Fix.** The saved number now means "columns when the phone is upright". The grid uses
`columns × (screen width ÷ screen's short side)`, rounded, at most 12. On a 20:9 phone
turned sideways, 3 becomes 7. Pinch still changes the saved number. A pure helper
`GridColumnRules.effective(base, size)` does the maths. `timelineDataProvider` becomes a
family keyed by the column count, and the timeline, memories and album grids pass in the
effective count read from `MediaQuery`. Folders, search and vault grids use the same helper.

Files: new `lib/core/domain/timeline/grid_column_rules.dart`,
`lib/providers/timeline_providers.dart`, `lib/screens/timeline/timeline_screen.dart`,
`lib/screens/memories/memories_screen.dart`, `lib/widgets/albums/album_media_grid.dart`,
`lib/screens/home/folders_tab.dart`, `lib/screens/search/search_screen.dart`,
`lib/screens/vault/vault_screen.dart`; tests `test/core/domain/timeline/grid_column_rules_test.dart`
and any test that reads `timelineDataProvider`.

### M7. Malayalam "Folders" tab breaks mid-word

**Cause.** "ഫോൾഡറുകൾ" is wider than a quarter of a phone's width at the label size, and
Flutter breaks a word that does not fit.

**Decision C.** I suggest the shorter "ഫോൾഡർ" (singular, as many Malayalam apps use for
tab labels). You know Malayalam better than me: tell me if you prefer another word.

Files: `lib/l10n/app_ml.arb`.

---

## Small issues

### S1. Editor: warning after "Save copy", and slow save

**Cause (warning).** "Leave?" is asked whenever the edit is not blank (`isDirty`). Saving
does not record that this edit was saved.

**Fix.** The edit notifier remembers the last saved edit. Leaving asks only if the edit
changed since then. Saving also stays possible (a second copy) but the button is off when
nothing changed since the last save.

**Cause (slow).** Save decodes the full 13 MP photo in Dart and encodes the JPEG in Dart.
Both are slow in pure Dart (several seconds each on a phone).

**Fix.** Encode the finished picture with Android's own encoder (`Bitmap.compress`, JPEG or
PNG) through the existing `ImageToolsChannelHandler`, which already does this for WEBP.
The original's EXIF (date, camera, GPS) is copied onto the new file with
`android.media.ExifInterface`, without the old small preview picture and with orientation
set to normal (same as today). If the native encoder fails, the Dart encoder is used. I
expect save time to drop by about half; I will measure before and after and tell you the
real numbers.

Files: `lib/providers/editor_providers.dart`, `lib/screens/editor/image_editor_screen.dart`,
`lib/services/editor/image_render_pipeline.dart`, `lib/services/convert/image_codec_channel.dart`,
`android/.../tools/ImageToolsChannelHandler.kt`; tests in `test/providers/editor_providers_test.dart`
(no warning after save; warning after a new change).

### S2. Privacy Scrubber

1. **No "saved" message.** The message is shown on the main screen's message area, which
   sits *under* the open sheet, so you cannot see it. Fix: the sheet gets its own message
   area (`ScaffoldMessenger` + transparent `Scaffold`), so the message shows on top.
2. **Saves to `Pictures/Gallery Transfers/`.** Fix: save beside the original with
   `publishFileTo` and `RestoreTargetRules.relativePathFor` (the Editor's rule), with
   `Pictures/Drishya Edits` as the fallback. Android 9 and older write the file directly,
   as the Editor does. Remove the unused `privacyExportDirectoryName` constant.
3. **Double space** in "Contains  Device Identifiers". The message has two slots and one is
   empty. Fix: one slot `{details}`, filled with only the items found, joined by ", ".
   The ml and sa texts keep their words; only the slot name changes.
4. **"GPS Geofence Shifter" cut off.** Fix: English label becomes "Shift location"
   ("EXIF Stripper" becomes "Strip data"), and the tab bar becomes scrollable so no
   language is ever cut. The ml/sa labels stay unless they also cut; I will check.

Files: `lib/widgets/privacy/media_privacy_sheet.dart`, `lib/widgets/privacy/privacy_audit_card.dart`,
`lib/services/privacy/privacy_export_service.dart`, `lib/core/constants/app_constants.dart`,
three ARB files; tests in `test/services/privacy/privacy_export_service_test.dart` (target folder).

### S3. Delete

1. **Asks twice.** This was on purpose (plan `20261205_145847_connect-ask-before-deleting`):
   with "Ask before deleting" on, picking "Move to trash" in the choice sheet then asks
   "Move to trash?" again. The tester found it annoying, and I agree: the choice sheet is
   already a question, and Undo is offered.

   **Decision A.** I suggest: the choice sheet counts as the question. Switch on → one
   sheet, then trash with Undo. Switch off → Delete moves to trash at once with Undo, no
   sheet ("Delete permanently" stays in the trash screen and the batch bar). Same rule in
   the batch bar. Permanent delete always asks, as now.
2. **Viewer closes.** After moving to trash, the viewer stays open and shows the next
   photo (or the previous one if it was the last). It closes only when nothing is left.
   Cause: the viewer pops itself, and also gives up when the photo it was opened with is
   gone from the list. Both are fixed.
3. **Trashed item offers "Edit".** The bars already hide Edit when `isTrash` is true, so
   I could not find the exact path in the code. I will add two guards: the viewer hides
   every edit tool while an item is in the trash or being trashed, and the editor refuses
   to open a trashed item (shows a message). **Please tell me where you saw it** (from
   the trash screen, or right after trashing in the viewer?) so I can test that path.

Files: `lib/screens/viewer/media_viewer_screen.dart`, `lib/widgets/viewer/viewer_dialogs.dart`,
`lib/widgets/batch/batch_action_bar.dart`, `lib/core/domain/batch/batch_action_rules.dart`,
`lib/screens/editor/image_editor_screen.dart`; tests `test/screens/viewer/media_viewer_screen_test.dart`,
`test/widgets/batch/batch_action_bar_test.dart`, `test/core/domain/batch/batch_action_rules_test.dart`.
`docs/architecture.md`: update the confirm-rule table.

### S4. Folders named "0" and repeated names

**Fix.** `FolderPathRules` learns two things:
- A storage root (`/storage/emulated/<n>`, or an SD card `/storage/XXXX-XXXX`) is marked
  as such; the screen shows "Internal storage" or "SD card" (two new keys, all languages).
- When two folders have the same name, each one shows its parent too, e.g.
  "Camera · DCIM" and "Camera · Pictures". Folder names are not translated, so no new
  keys are needed for this.

Files: `lib/core/domain/albums/folder_path_rules.dart` (or its current location),
`lib/models/album_summary.dart` (`storageRootKind`, `parentHint`),
`lib/repositories/album_repository.dart`, `lib/widgets/albums/album_card.dart`,
three ARB files; tests for the rules and the repository.

### S5. Photo dates (copied photos under "Today")

**Cause.** The timeline sorts by Android's `DATE_TAKEN`, or the file date when that is
empty. Some copy tools leave `DATE_TAKEN` empty or set it to the copy time, while the date
inside the photo (EXIF `DateTimeOriginal`) is right. Details reads EXIF, the timeline does
not.

**Fix.**
1. Database migration: two new columns, `exif_date_taken` (nullable) and
   `exif_date_checked` (0/1). A scan never overwrites them.
2. After each scan, a background step reads only the EXIF date for photos not yet
   checked, in batches of 100, through a new native method `readExifDates(uris)` (header
   only). Each photo is read once in its life.
3. Sort, group and date filters use `exif_date_taken`, then `date_taken`, then the file date.
   `MediaItem.effectiveDate` follows the same order.

Cost: the first run after the update reads the EXIF header of every photo once (about
1–3 ms each, in the background; the timeline is usable meanwhile and dates move into place
as batches finish).

Files: `lib/repositories/database/database_helper.dart`, `database_constants.dart`,
`media_dao.dart`, `lib/models/media_item.dart`, `lib/services/media/media_scanner_service.dart`,
new `lib/services/media/exif_date_backfill_service.dart`, `lib/services/media/media_store_channel.dart`,
`android/.../tools/ImageToolsChannelHandler.kt` (or the media handler);
tests for the migration (`test/repositories/database/`), the DAO sort, and the backfill service.

### S6. Trim has no preview

**Fix.** Show two frames above the trim bar, labelled with the existing "Start" and "End"
words, using the same frame loader the Frame tab already uses. They update when a handle
is let go (not on every pixel of a drag, to keep it smooth). No new package, no new player.

Files: `lib/screens/video/video_tools_screen.dart`, new `lib/widgets/video/trim_preview_row.dart`;
test `test/widgets/video/trim_preview_row_test.dart`.

### S7. "Privacy Scrubber" shown twice

**Decision B.** I suggest removing the toolbar button and keeping the menu item. The top
bar is crowded and cuts off the file name, and the scrubber is not a daily action. The
other choice is to keep the button and drop the menu item.

Files: `lib/widgets/viewer/viewer_app_bar.dart`; its widget test.

---

## New and changed text

| Key | Change |
|-----|--------|
| `bodyCleanerSimilarWarning` | New: "Check each picture before deleting." |
| `labelFolderInternalStorage` | New: "Internal storage" |
| `labelFolderSdCard` | New: "SD card" |
| `bodyPrivacyAuditSensitiveDetails` | Slots `{gps} {camera}` → `{details}` |
| `labelPrivacyTabStripper` / `labelPrivacyTabGeofence` | English shortened |
| `tabFolders` (ml) | "ഫോൾഡർ" (Decision C) |
| `bodyEditorOpenTrashed` | New: "Restore this item from the trash to edit it." |

New Sanskrit text will be marked for your review in the change log (G9 rule).

## Checks

- `flutter gen-l10n`, `dart format .`, `flutter analyze` (zero issues), `flutter test`.
- On a phone (you run): quick flick in viewer; Square + rotate + save; duplicate scan on
  screenshots; landscape grid; Malayalam tab; editor save time and leave warning; scrubber
  save message and folder; trash from viewer; folders list; a copied old photo's date;
  trim preview.
- No Gradle build by me unless you ask. If one is run: `android\gradlew --stop` afterwards.

## Not in this plan

- A full video player with "play selection" for Trim (bigger change; the two frames cover
  the main need).
- Reading text inside screenshots to compare them (would need on-device OCR per picture).
