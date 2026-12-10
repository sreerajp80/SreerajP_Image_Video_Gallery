# Plan: Share photos and videos to other apps

**Status:** completed

## What the issue is

The user cannot send a photo or video from the app to another app (WhatsApp, Files, Gmail,
Bluetooth, Nearby Share and so on). Every normal gallery has a "Share" button; this one does not.

What exists today:

- `lib/services/platform/share_service.dart` and the Kotlin `shareFile` method in
  `IntentChannelHandler.kt` can open Android's share sheet, but only for a file the app first
  writes into its own `cache/shared_media/` folder.
- The only caller is the privacy sheet (shield button): "share a copy with EXIF removed" and
  "share a copy with the location moved". Both are photo-only and hidden behind the privacy
  screen. There is no plain Share for one item, for a video, or for many selected items.

## The idea

Hand Android the item's own MediaStore address (`content://media/...`) with a one-time read
grant, using `ACTION_SEND` for one item and `ACTION_SEND_MULTIPLE` for many. Android's share
sheet then lets the user pick the app.

Why not copy the file into the cache first (the way the privacy share does)?

- A 2 GB video would be copied before the sheet even opens: slow, and it fills the cache.
- The receiving app reads straight from MediaStore, exactly as it does from Google Photos.
- The wallpaper feature already hands out MediaStore addresses this way, with the same
  "MediaStore only" check in Dart and again in Kotlin. This copies that proven pattern.

The original file is only read, never changed (hard rule 4). No network code is added: the
receiving app is the user's own choice and makes its own connections (hard rule 2 untouched).

## Where Share appears

1. **Viewer top bar:** a new Share circle button (icon `Icons.share_outlined`, localized
   tooltip), next to the favourite star. Hidden for items in the trash.
2. **Multi-select bar:** a new `BatchAction.share`. It works like "Transfer": not a batch run,
   it just opens the share sheet for the selected items. Placement is an open question below.

Not included (on purpose):

- **Vault items.** They are encrypted and private. Sharing one would need a decrypted copy in
  the cache, which is a separate decision with its own risks.
- **Trashed items.** Another app may not be able to read them.

## Files to change

| File | Change |
|------|--------|
| `lib/core/domain/share/share_rules.dart` (new) | Pure rules: `canShareItem(item)` (not trash, not vaulted, MediaStore `content://media/` address); `shareMimeTypeFor(items)` (exact type for one item; `image/*`, `video/*` or `*/*` for many) |
| `lib/services/platform/share_service.dart` | New `shareMediaUris({uris, mimeType, chooserTitle})` calling a new channel method. Logs only the error code, never an address |
| `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/IntentChannelHandler.kt` | New `shareMediaUris` method: refuses any address that is not `content://media/...`, refuses an empty list or more than `batchMaxSelectionSize` (500); builds `ACTION_SEND` / `ACTION_SEND_MULTIPLE` with `ClipData` + `FLAG_GRANT_READ_URI_PERMISSION` (the `ClipData` is what makes the grant cover every item in a multi-share) |
| `lib/widgets/viewer/viewer_app_bar.dart` | New optional `onShare` callback and Share button |
| `lib/screens/viewer/media_viewer_screen.dart` | `_share(item)` method; snackbar on failure |
| `lib/models/batch/batch_action.dart` | New `share` action (accepts every type) |
| `lib/core/domain/batch/batch_action_rules.dart` | Put `share` in the quick row or the "More" sheet (see open question) |
| `lib/widgets/batch/batch_action_bar.dart` | Handle `share` like `transfer` (no runner); icon and label |
| `lib/providers/privacy_providers.dart` (or a new `share_providers.dart`) | Keep `shareServiceProvider` where widgets can reach it without importing a service |
| `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` | New keys, real translations in all three, `@key` descriptions in `app_en.arb` |
| `test/core/domain/share/share_rules_test.dart` (new) | Rules tests |
| `test/services/platform/share_service_test.dart` | Tests for the new method (arguments sent, failure returns false) |
| `test/core/domain/batch/batch_action_rules_test.dart` | Update for the new action |
| `test/widgets/viewer/…` | Share button shows for a normal item, hidden in trash |
| `docs/security.md` | §20-style note: what Share hands out (MediaStore read grant only, never a private file), the two checks |
| `docs/architecture.md` | One line for share rules and the new channel method |

Generated l10n files are rebuilt with `flutter gen-l10n`, not edited by hand.

### New text (short, per §8.6)

| Key | English | Malayalam | Sanskrit (needs owner review) |
|-----|---------|-----------|-------------------------------|
| `labelShare` | Share | പങ്കിടുക | वितीर्यताम् |
| `titleShareChooser` | Share with | ഇതിലൂടെ പങ്കിടുക | अनेन वितीर्यताम् |
| `errorShareFailed` | Could not open the share list | പങ്കിടൽ പട്ടിക തുറക്കാനായില്ല | वितरणसूची उद्घाटयितुं न शक्यते |

"Share" uses the glossary word (`sanskrit_malayalam.md` §4.4: Share → वितीर्यताम्). The other two
Sanskrit lines need the owner's review, as for any new Sanskrit.

## How it will be checked

- `dart format .`, `flutter analyze` (zero issues), `flutter test` (incl. the l10n tests).
- By hand on a phone (you run it): share one photo to WhatsApp, one video to Files, five mixed
  items from multi-select, and check that the trash viewer shows no Share button.

## Security impact

Touches a platform folder (Kotlin) and outgoing intents. No new permission, no manifest change,
no new dependency, no `FileProvider` change. Only MediaStore addresses (`content://media/...`)
can be shared, checked in Dart and again in Kotlin, so the vault, cache and app-private files can
never leave this way. The read grant is one-time and per item. Note: a shared original keeps its
EXIF data, including GPS. The privacy sheet's "share without location" stays for that case.

## Open questions

1. **Multi-select placement:** the quick row holds 4 actions + "More" (Transfer, Favourite,
   Add to album, Delete). Put Share in the quick row (swap out Favourite, which moves to "More"),
   or put Share in "More"? My suggestion: quick row, swapping Favourite, because Share is used far
   more often.
2. **Location warning:** should Share warn when a photo has GPS data ("This photo shows where it
   was taken. Share anyway / Remove location first")? My suggestion: not in this change — keep
   Share simple and plan the warning as a separate, optional setting.
