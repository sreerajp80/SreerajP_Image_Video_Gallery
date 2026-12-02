# Editor "Save copy" fails on Android 10

**Status:** completed

## The issue

On the test phone (Android 10), "Save copy" in the editor fails with "The copy could not be
saved". The original is safe; only the copy is missing.

Cause (from the code, and confirmed on the phone — see "Evidence" below):

- `EditorSaveService.saveCopy` (`lib/services/editor/editor_save_service.dart`) writes the copy with
  a plain `File` write (`AtomicSaver.writeBytes`) into the **same folder as the original**, for
  example `DCIM/Camera/IMG_1234_edit1.jpg`.
- On Android 10, scoped storage blocks an app from creating files in shared folders through the
  plain file path. The manifest has no `requestLegacyExternalStorage`, and
  `WRITE_EXTERNAL_STORAGE` is capped at Android 9 (`maxSdkVersion="28"`). So the write fails and
  the user sees "save failed".
- Android 11 and newer allow creating a photo in `DCIM/` or `Pictures/` through the file path, so
  the same code works there. That is why this was not seen on newer phones.

The app already has the right tool for this. The vault restore and the Wi-Fi receive add files to
the gallery **through MediaStore** (Android's media database): insert a hidden ("pending") row,
write the bytes, then make it visible. `MediaStoreWriter.insertPending` /
`MediaStoreWriter.finish` / `abort` in Kotlin do exactly this, and
`RestoreTargetRules.relativePathFor` already works out the MediaStore folder (`DCIM/Camera`) from a
file path, with a fallback when the folder is not one MediaStore accepts.

## The fix

1. **New platform method `publishFileTo`** (`MediaStoreChannelHandler.kt`). It takes a staged file,
   a display name, a MIME type and a full relative folder such as `DCIM/Camera`. It checks the
   folder again with `MediaStoreWriter.isAllowedRelativePath` (Dart is not trusted alone), then
   uses `insertPending` → copy bytes → `finish` (or `abort` on any error, so no half-file is left).
   It returns the new file's uri and path. Android 10+ only; below 10 it returns an error.
2. **Dart side** (`lib/services/media/media_store_channel.dart`): add `publishFileTo(...)` to the
   `MediaStoreChannel` interface, the platform class, and `FakeMediaStoreChannel` in tests.
3. **Folder choice** (`lib/core/domain/vault/restore_target_rules.dart`): give
   `relativePathFor` an optional `fallback` argument, so the editor can reuse it with its own
   fallback folder. Default stays `Pictures/Drishya Restored`, so the vault is unchanged.
4. **`EditorSaveService`** gets the channel and the Android version (injected, so it can be tested):
   - **Android 10 and newer:** render → write bytes to a temp file in the app's own cache →
     `publishFileTo` into the original's folder (e.g. `DCIM/Camera`) → delete the temp file
     (always, even on error). The `_editN` name is still chosen the same way; if MediaStore finds a
     clash anyway, it renames the file itself.
   - If the original is in a folder MediaStore does not accept for photos (for example `Download/`
     or a WhatsApp folder), the copy goes to `Pictures/Drishya Edits` instead.
   - **Android 9 and older:** unchanged (plain file write, as today).
   - I use MediaStore on **all** Android 10+ versions, not only 10, so there is one code path, and
     the new file is in the gallery index at once. Honest downside: on Android 11+ a copy of a photo
     that sits in `Download/` will now go to `Pictures/Drishya Edits`, not beside the original.
5. **`lib/providers/editor_providers.dart`**: build `EditorSaveService` with the channel and version.
6. **`lib/core/constants/app_constants.dart`**: `editorFallbackDirectory = 'Pictures/Drishya Edits'`.

## Files to change

- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/media/MediaStoreChannelHandler.kt`
- `lib/services/media/media_store_channel.dart`
- `lib/core/domain/vault/restore_target_rules.dart`
- `lib/services/editor/editor_save_service.dart`
- `lib/providers/editor_providers.dart`
- `lib/core/constants/app_constants.dart`
- `test/services/media/fake_media_store_channel.dart`
- `test/services/editor/editor_save_service_test.dart` — Android 10+ path uses `publishFileTo` with
  the right folder and name; fallback folder for `Download/`; temp file is deleted on success and
  on failure; Android 9 path unchanged; a channel error becomes `EditorSaveException`.
- `test/core/domain/vault/restore_target_rules_test.dart` — the new `fallback` argument.
- `docs/security.md` — one line in the storage section: editor copies are written through MediaStore
  on Android 10+.

## Security impact

No new permission, no new package, no network. It moves the save **onto** MediaStore, which is
what hard rule 3 asks for. The folder from Dart is checked again in Kotlin. The original is still
only read; it is never opened for writing.

## Testing

1. `flutter analyze`, `flutter test`, `dart format .`.
2. Dev build on the **Redmi (Android 10) only**: save an edit of a camera photo → copy appears in
   `DCIM/Camera` with `_edit1`, shows in the gallery, full size; save again → `_edit2`; save an
   edit of a photo in `Download/` → copy in `Pictures/Drishya Edits`.
3. Stop Gradle daemons after the build. Do not change the phone's rotation settings.

## Evidence

On the test phone (Android 10), with a 13 MP photo and the Sepia filter: after about 25 seconds
of rendering, the app shows **"The copy could not be saved"** and no `_edit` file is created
anywhere under shared storage. The rendering part works; the failure is the final file write.

Side note, not fixed here: the full-size render itself takes about 25 seconds on this low-end
phone, because Save decodes and processes the full photo in plain Dart.

## Not in this plan — same bug elsewhere

`OutputNamingService.saveBytes` uses the same "plain file write beside the original" pattern, so
these features very likely fail on Android 10 too: Convert, batch convert/resize, PDF export, GIF
export, video frame grab, and vault export. Once `publishFileTo` exists, each can move to it. I
suggest a second plan for those after this one is checked on the phone.
