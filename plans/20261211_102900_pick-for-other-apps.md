# Plan: Let other apps pick photos and videos from Drishya

**Status:** completed

## What the issue is

When another app asks the user to choose a photo or video (WhatsApp, QR Forge, Folio, a
browser upload button and so on), Android shows a list of apps that can answer. Drishya is
never in that list.

Tested on two Android 10 phones with `cmd package query-activities`:

| Request from the other app | Apps Android offers today |
|---|---|
| `ACTION_GET_CONTENT`, `image/*` | Files, Mi File Manager, Mi Gallery, Vault Files |
| `ACTION_PICK`, `image/*` | Mi File Manager, Mi Gallery |
| Drishya | not offered for either |

Why: the manifest only declares `ACTION_VIEW` ("I can show a photo"). It never declares
`ACTION_GET_CONTENT` or `ACTION_PICK` ("I can choose a photo and hand it back"), and there is
no code that sends a chosen item back with `setResult`.

## The idea (owner's choice: the normal timeline)

When Drishya is opened by a pick request, it opens the **normal timeline in "pick mode"**:

- A bar at the top says "Choose a photo" / "Choose a video" / "Choose an item" (from the
  requested type), with a close (X) button that cancels.
- Only items of the requested type are shown (photos only if the caller asked for
  `image/*`, and so on). Trash and vault items are never shown or returned.
- **Tap = choose.** It does not open the viewer. With one item allowed, a tap returns it at
  once. If the caller allows many (`EXTRA_ALLOW_MULTIPLE`), taps tick items and a "Done (n)"
  button returns them all.
- The bottom tab bar and the batch action bar are hidden in pick mode, so the user cannot
  wander into delete, vault or edit while another app is waiting.
- Back or X returns "cancelled" (`RESULT_CANCELED`) to the caller.

### What the other app receives (the Android standard)

- The item's own MediaStore address, `content://media/external/images/media/<id>` or
  `.../video/media/<id>`, the same address the Share button already sends and that tested
  fine with QR Forge and Folio.
- `FLAG_GRANT_READ_URI_PERMISSION`: a read-only grant for that item only, which ends when the
  caller is done. No write grant, no persistable grant.
- One item: `Intent.data` + `ClipData`. Many items: `ClipData` with every address (the
  standard way for `EXTRA_ALLOW_MULTIPLE`) and `data` set to the first, for older callers.
- The MIME type of the item is set on the result.
- Nothing is copied, so a 2 GB video returns instantly.

### Step 0: a quick check before the real work (spike)

Risk: Android only lets an app pass on a grant for a URI it can read itself. Drishya holds
photo/video permission, so MediaStore should allow it (other galleries do this), but I am
not fully sure on every Android version. First I will add only the manifest entry and a
minimal Kotlin `setResult` of a fixed item, and test from QR Forge / Folio on both phones.

- If it works: continue with the plan as written.
- If Android refuses the grant: stop and come back to you. The fallback is to return a copy
  through the existing FileProvider (`cache/shared_media/`). That works but is slow for big
  videos and fills the cache, so it is your decision, not mine.

The spike code is temporary and is replaced by the real code in the same change.

### Activity and task

The pick runs in the existing `MainActivity`. A result can only be returned when the
activity is started inside the caller's task, without `FLAG_ACTIVITY_NEW_TASK`. `taskAffinity=""`
only matters with `NEW_TASK`, and `singleTop` makes a new instance in the caller's task, so
this should work as is. The spike above checks it too. If it does not, a small
`PickActivity` alias would be added (noted, not planned).

A pick request starts its own Flutter engine (a new instance in the caller's task). This is
normal, but it means a cold start; in a release build that is about a second.

## Files to change

| File | Change |
|------|--------|
| `android/app/src/main/AndroidManifest.xml` | Two new intent filters on `MainActivity`: `GET_CONTENT` (`DEFAULT` + `OPENABLE`, `image/*`, `video/*`) and `PICK` (`DEFAULT`, `image/*`, `video/*`, and the `vnd.android.cursor.dir/image` and `.../video` types used by older apps). Comment on why. |
| `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/IntentChannelHandler.kt` | `getInitialPickRequest` (returns `{ kind: image/video/any, allowMultiple }` read from the launch intent, `null` when it is not a pick); `finishPick(uris, mimeTypes)` which checks every address is `content://media/<volume>/<images or video>/media/<id>` (same gate as Share), refuses an empty list or more than 500, builds the result with `ClipData` + read grant, calls `setResult(RESULT_OK)` and `finish()`; `cancelPick()` → `RESULT_CANCELED` + `finish()`. |
| `lib/core/domain/pick/pick_rules.dart` (new) | Pure rules: `PickKind` from a MIME type (`image/*` → photos, `video/*` → videos, `*/*` or several → both); `mediaTypesFor(kind)`; `canPickItem(item)` (not trash, not vaulted, MediaStore address; reuses `canShareItem`). |
| `lib/models/pick/pick_request.dart` (new) | Immutable `PickRequest { kind, allowMultiple }`, `const`, `copyWith`. |
| `lib/services/intent/pick_service.dart` (new) | Wraps the three channel methods. Logs only error codes, never an address. |
| `lib/providers/pick_providers.dart` (new) | `pickServiceProvider`; `pickRequestProvider` (null when not picking, read once at start); `pickControllerProvider` with `choose(item)`, `finishMultiple(items)`, `cancel()`. |
| `lib/main.dart` or app start-up (wherever `mediaIntentControllerProvider.start` is called) | Read the pick request at start. When picking, do not handle "Open with" links. |
| `lib/providers/timeline_providers.dart` | When picking, the timeline filter limits `mediaTypes` to the requested kind. The user's own saved filter is not changed. |
| `lib/screens/timeline/timeline_screen.dart` | In pick mode: pick app bar instead of the normal one; tap calls `choose` (single) or ticks (multiple); long-press does nothing in single mode; no batch bar. |
| `lib/widgets/pick/pick_app_bar.dart` (new) | Title for the kind, X (tooltip), "Done (n)" when many are allowed. |
| `lib/screens/home/home_shell_screen.dart` | Hide the tab bar while picking (timeline only). |
| `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` | New keys (below), real translations, `@key` descriptions in `app_en.arb`. Then `flutter gen-l10n`. |
| `test/core/domain/pick/pick_rules_test.dart` (new) | Kind from MIME, which items can be picked. |
| `test/services/intent/pick_service_test.dart` (new) | Arguments sent, failures handled. |
| `test/providers/pick_providers_test.dart` (new) | Single choose sends one address; multiple sends all; trash/vault items refused; cancel. |
| `test/screens/home/…` (pick mode widget test) | Pick bar shows, tab bar hidden, tap does not open the viewer. |
| `docs/security.md` | Add to the intents section: what pick hands out (MediaStore read grant for the chosen item only), the two checks (Dart and Kotlin), vault and trash never returned. |
| `docs/architecture.md` | One paragraph on pick mode and the new channel methods. |

Generated l10n files are rebuilt, never edited by hand.

### New text (short, §8.6)

| Key | English | Malayalam | Sanskrit (needs owner review) |
|-----|---------|-----------|-------------------------------|
| `titlePickPhoto` | Choose a photo | ഫോട്ടോ തിരഞ്ഞെടുക്കുക | चित्रं चीयताम् |
| `titlePickVideo` | Choose a video | വീഡിയോ തിരഞ്ഞെടുക്കുക | चलचित्रं चीयताम् |
| `titlePickAny` | Choose an item | ഒരു ഇനം തിരഞ്ഞെടുക്കുക | वस्तु चीयताम् |
| `labelPickDone` | Done ({count}) | പൂർത്തിയായി ({count}) | सम्पन्नम् ({count}) |
| `tooltipPickCancel` | Cancel | റദ്ദാക്കുക | निरस्यताम् |
| `errorPickFailed` | Could not send the item | ഇനം അയയ്ക്കാനായില്ല | वस्तु प्रेषयितुं न शक्यते |

The Sanskrit lines will be checked against the glossary in
`docs/guidelines/language_packs/sanskrit_malayalam.md` §4.4 while writing; all new Sanskrit
needs your review.

## Not included (on purpose)

- Folders and Albums tabs in pick mode. You chose the normal timeline; the tabs can be added
  later if wanted.
- Picking from the vault. Vault items are private and encrypted; returning one would need a
  decrypted copy.
- `ACTION_OPEN_DOCUMENT` (the system file picker's own sidebar). That needs a
  `DocumentsProvider`, a much bigger change.
- The video top-bar bug found in testing (buttons not answering when a second "Open with"
  opens a video over a viewer). Separate fix, separate plan.

## How it will be tested

1. `flutter analyze` clean, `dart format .`, `flutter test` all green.
2. Install the dev build on both phones.
3. `cmd package query-activities` for `GET_CONTENT` and `PICK`: Drishya must now be listed.
4. From QR Forge and Folio ("choose image"): Drishya appears, timeline opens in pick mode,
   tap returns the photo, and the caller shows it. `dumpsys activity permissions` shows a
   read grant for that one address only.
5. A multi-select caller (Folio, if it allows multiple): tick 3, Done, all 3 arrive.
6. Back and X return nothing and the caller is not broken.
7. A video request shows only videos.
8. Opening Drishya normally afterwards: normal timeline, tabs back, nothing left in pick mode.
9. After the build: `android\gradlew --stop`, and no Gradle/Kotlin daemon left.

## Security impact

Touches the manifest (two new exported intent filters on an already-exported activity) and
outgoing URI grants. Pick returns only a read grant for the one MediaStore item the user
tapped. Two checks (Dart `canPickItem`, Kotlin address shape) stop any vault, cache or
database file going out. No new permission, no network, no write grant, no persistable
grant. The caller learns nothing the user did not choose.
