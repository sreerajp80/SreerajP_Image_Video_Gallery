# Change log: Share photos and videos to other apps

Implements plan: `plans/20261210_063059_share-to-other-apps.md`

## What changed

Users can now send photos and videos to other apps (WhatsApp, Files, Gmail, Bluetooth and so on)
through Android's share sheet: one item from the viewer, or many from multi-select.

Items go out by their own MediaStore address (`content://media/...`) with a one-time, read-only
grant. Nothing is copied, so even a large video opens the sheet at once. The original file is
only read, never changed.

### New files

- `lib/core/domain/share/share_rules.dart`: pure rules. `canShareItem` (not trash, not vault,
  MediaStore address only), `shareableItems`, and `shareMimeTypeFor` (exact type for one item;
  `image/*`, `video/*` or `*/*` for several).
- `test/core/domain/share/share_rules_test.dart`: tests for those rules.

### Changed files

- `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/IntentChannelHandler.kt`: new
  `shareMediaUris` method. Refuses any address that is not `content://media/...`, an empty list,
  or more than 500 items. Uses `ACTION_SEND` for one item and `ACTION_SEND_MULTIPLE` for many,
  with the addresses also put in `ClipData` so the read grant covers every item.
- `lib/services/platform/share_service.dart`: new `shareMediaUris` method. The channel can now be
  passed in (for tests) and uses `AppConstants.intentChannelName`. Logs only the error code.
- `lib/widgets/viewer/viewer_app_bar.dart`: new optional `onShare` callback and a Share button
  next to the favourite star, shown only when `canShareItem` allows the item.
- `lib/screens/viewer/media_viewer_screen.dart`: `_share` opens the sheet; a snackbar shows if
  it fails.
- `lib/models/batch/batch_action.dart`: new `BatchAction.share` (accepts every media type).
- `lib/core/domain/batch/batch_action_rules.dart`: Share joins the quick row in place of
  Favourite; Favourite moves to the top of the "More" sheet.
- `lib/widgets/batch/batch_action_bar.dart`: Share is handled like Transfer (no batch run, no
  confirm step, selection kept); icon and label added.
- `lib/providers/batch_providers.dart`, `lib/services/batch/gallery_batch_handler.dart`: the new
  action added to their `switch` statements (nothing to do per file).
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb`: new keys `labelShare`, `titleShareChooser`,
  `errorShareFailed` in all three languages; generated files rebuilt with `flutter gen-l10n`.
- Tests: `test/services/platform/share_service_test.dart` (new method),
  `test/core/domain/batch/batch_action_rules_test.dart` and
  `test/widgets/batch/batch_action_bar_test.dart` (new quick row),
  `test/widgets/viewer/viewer_app_bar_test.dart` (Share button shown, hidden in trash, hidden
  without a callback).
- `docs/security.md` (§10 Android): what Share hands out and the two checks.
- `docs/architecture.md`: short "Sharing out" note.

## Checks

- `dart format`: clean. `flutter analyze`: no issues. `flutter test`: all 2,744 tests pass.
- Not yet done: a Kotlin compile (Gradle build) and a hand test on a phone.

## Open items

- The Sanskrit strings `titleShareChooser` (अनेन वितीर्यताम्) and `errorShareFailed`
  (वितरणसूची उद्घाटयितुं न शक्यते।) need the owner's review. `labelShare` uses the glossary word.
- A shared original keeps its EXIF data, including GPS. A warning before sharing a photo with a
  location was left out on purpose; it can be a separate change.
