# Editor "Save copy" works on Android 10

Implements plan: `plans/20261201_203116_editor-save-android10.md`

## What changed

- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/media/MediaStoreChannelHandler.kt` — new
  method `publishFileTo`. It adds a staged photo to a full MediaStore folder (e.g. `DCIM/Camera`):
  hidden row → bytes → visible, and removes the row on any failure. It checks the folder
  (`MediaStoreWriter.isAllowedRelativePath`), the file name and the MIME type (`image/*` only)
  again in Kotlin. Below Android 10 it answers `supported: false`.
- `lib/services/media/media_store_channel.dart` — `publishFileTo` on the interface and the
  platform class. Returns null below Android 10.
- `lib/core/domain/vault/restore_target_rules.dart` — `relativePathFor` takes an optional
  `fallback` folder. The vault keeps its default `Pictures/Drishya Restored`.
- `lib/services/editor/editor_save_service.dart` — on Android 10+ the copy is staged in the app's
  temp folder, published into the original's folder (or `Pictures/Drishya Edits`), and the staged
  file is always deleted. Android 9 and older keep the plain file write. New `targetFolderFor`.
- `lib/providers/editor_providers.dart` — the save service gets the MediaStore channel.
- `lib/core/constants/app_constants.dart` — `editorFallbackDirectory`.
- `docs/security.md` §5 — one bullet on how editor copies are written.

**One change from the plan:** the plan said the Android version would be passed into the save
service. The app has no Dart helper for that, so instead Kotlin answers "not supported" below
Android 10 and Dart then uses the old file write. Same behaviour, less wiring.

## Tests

- `test/services/editor/editor_save_service_test.dart` — camera photo goes to its own folder with
  the right name and bytes; `Download` photo goes to `Pictures/Drishya Edits`; staged file removed
  after success and after failure; refused publish becomes `EditorSaveException`; Android 9 path
  writes beside the original and leaves it untouched; `targetFolderFor`.
- `test/core/domain/vault/restore_target_rules_test.dart` — the new `fallback` argument.
- `test/services/media/fake_media_store_channel.dart` — fake `publishFileTo`.
- `flutter analyze`: no issues. `flutter test`: all 2661 tests pass.

## Checked on the test phone (Android 10)

- Before: "The copy could not be saved", no file.
- After: Sepia edit of a 13 MP camera photo saved as `DCIM/Camera/..._edit1.jpg`, 4160 × 3120
  (same as the original), sepia as expected. It took about 50 seconds, almost all of it the
  full-size render.
- Not checked on the phone: the `Download` → `Pictures/Drishya Edits` case and a second save
  (`_edit2`); the phone was being used. Both are covered by unit tests.

## Found but not changed

- The timeline thumbnail of the saved copy shows the original colours, not the edit. The most
  likely cause is that the copy carries over the original's EXIF data, including its small
  embedded preview picture, which the thumbnail code shows. Needs its own plan.
- Same Android 10 write bug in Convert, batch, PDF export, GIF export, video frame and vault
  export (`OutputNamingService.saveBytes`). They can now move to `publishFileTo`.
