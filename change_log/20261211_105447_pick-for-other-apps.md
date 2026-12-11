# Change log: let other apps pick photos and videos from Drishya

Implements plan: `plans/20261211_102900_pick-for-other-apps.md` (all parts).

## What was wrong

When another app asked the user to "choose a photo/video" (`ACTION_GET_CONTENT` or
`ACTION_PICK`), Android never offered Drishya. The manifest declared only `ACTION_VIEW`, and
there was no code to send a chosen item back.

## What changed

### Step 0 check (spike)

A temporary `MainActivity.onCreate` answered every pick with the newest photo. Tested from
ContactSphere ("Add photo → Choose from gallery → Drishya" in Android's system picker): the
caller received `content://media/external/images/media/<id>` with a read grant and showed the
photo. So Android lets Drishya pass on a MediaStore read grant, and the FileProvider-copy
fallback was not needed. The spike code was removed and replaced by the real code below.

### Android

- `android/app/src/main/AndroidManifest.xml`: two new intent filters on `MainActivity`:
  `GET_CONTENT` (`DEFAULT` + `OPENABLE`, `image/*`, `video/*`) and `PICK` (`image/*`, `video/*`,
  `vnd.android.cursor.dir/image`, `vnd.android.cursor.dir/video`), with a comment.
- `android/.../tools/IntentChannelHandler.kt`: three new methods on the intents channel:
  - `getInitialPickRequest`: `{ kind: image | video | any, allowMultiple }` from the launch intent
    (`EXTRA_MIME_TYPES`, then the type, then a MediaStore folder address), or null.
  - `finishPick(uris, mimeTypes)`: accepts only
    `content://media/<volume>/<images|video>/media/<id>`, refuses several items unless the caller
    set `EXTRA_ALLOW_MULTIPLE`, refuses over 500, and refuses when the activity was not started to
    pick. Sets `data` (with type for one item) and `ClipData`, adds
    `FLAG_GRANT_READ_URI_PERMISSION`, `setResult(RESULT_OK)`, `finish()`.
  - `cancelPick`: `RESULT_CANCELED` and `finish()`.
- `android/.../MainActivity.kt`: unchanged in the end (spike added and removed).

### Dart

- `lib/models/pick/pick_request.dart` (new): `PickKind` and immutable `PickRequest`.
- `lib/core/domain/pick/pick_rules.dart` (new): `mediaTypesForPick`, `canPickItem` (no trash, no
  vault, right kind, same address shape as Kotlin), `pickMimeTypeFor`.
- `lib/services/intent/pick_service.dart` (new): channel wrapper; never throws; logs codes only.
- `lib/providers/pick_providers.dart` (new): `pickServiceProvider`, `pickRequestProvider`
  (overridden in `main()`), `isPickingProvider`, `PickController` / `pickControllerProvider`.
- `lib/main.dart`: reads the pick request before the first frame and overrides
  `pickRequestProvider`; skips "Open with" handling while picking.
- `lib/providers/timeline_providers.dart`: while picking, the timeline shows only the requested
  media types. The user's own filter is not changed.
- `lib/screens/timeline/timeline_screen.dart`: pick bar instead of the normal or selection bar;
  tap returns the item (single) or ticks it (multiple); no batch bar while picking.
- `lib/widgets/pick/pick_app_bar.dart` (new): title by kind, X to cancel, "Done (n)".
- `lib/screens/home/home_shell_screen.dart`: tab bar hidden and timeline forced while picking; no
  "Manage media" question while picking.
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb`: `titlePickPhoto`, `titlePickVideo`,
  `titlePickAny`, `labelPickDone`, `tooltipPickCancel`, `errorPickFailed`. Sanskrit uses the
  glossary words (चीयताम्, दृश्यम्, समाप्तम्, निरस्यताम्, प्रेषयितुं); **the new Sanskrit needs the
  owner's review**. Generated files rebuilt with `flutter gen-l10n`.

Small difference from the plan: Sanskrit "Done" uses the glossary word समाप्तम् instead of the
plan's सम्पन्नम्, video uses दृश्यम् (glossary) instead of चलचित्रम्, and "item" uses माध्यमम्
(the word the app already uses for media).

### Tests (new)

- `test/core/domain/pick/pick_rules_test.dart`: request parsing, media types, which items may be
  picked (wrong kind, trash, vault, `file` rows, folders, picker links, file-provider and `file://`
  addresses refused), MIME type.
- `test/services/intent/pick_service_test.dart`: arguments sent, null and failure handling.
- `test/providers/pick_providers_test.dart`: single sends one, multiple sends all in order, bad
  items left out, refusal reported, nothing happens without a request, cancel.
- `test/screens/home/timeline_pick_mode_test.dart`: pick bar replaces the normal bar, title by
  kind, X cancels, normal start unchanged, Malayalam and Sanskrit titles.

### Docs

- `docs/security.md`: new entry-point row (§3.1) and a "Pick for other apps" note (§10).
- `docs/architecture.md`: start-up steps 4a/5/6, a "Pick for other apps" note (§13) and the
  `intents` channel row.

## Verification

- `dart format`: clean. `flutter analyze`: no issues. `flutter test`: all 2783 tests pass.
- Dev build installed on both test phones (Android 10).
- `cmd package query-activities`: Drishya Dev is now listed for `GET_CONTENT image/*` and
  `PICK image/*` on both phones (before: not listed).
- ContactSphere → Add photo → Choose from gallery: "Drishya Gallery Dev" appears under "Browse
  files in other apps"; Drishya opens as "Choose a photo" with no tab bar; tapping a photo closes
  Drishya and ContactSphere shows it. `dumpsys activity permissions`: ContactSphere holds a read
  grant (mode read only, not persistable) for that one address. No contact was saved.
- X and the Back button both return "cancelled"; the caller is not broken.
- Video request with "allow multiple" (sent from adb): only the 7 videos show, "Choose a video",
  ticks work, "Done (2)" closes the app with no error.
- A normal start afterwards shows the normal timeline with tabs.
- Gradle daemons stopped after the builds.

## Limits (not bugs in this app)

- Apps that hard-code their own picker (MIUI Notes opens `com.miui.gallery` directly) or that use
  Android's system photo picker (for example `image_picker` from Android 16) never list other
  apps. WhatsApp uses its own in-app gallery. Drishya can only appear where the caller lets
  Android ask.

## Side findings (not changed here)

- ContactSphere Dev asked for permissions five times within one second when it came back to the
  front. That belongs to ContactSphere's own repository.

## Security impact

Two new exported intent filters on the already-exported main activity, and outgoing read grants.
Only the MediaStore row the user tapped goes out, read-only and not persistable, checked in Dart
and again in Kotlin. Vault, trash, cache and database files cannot be returned. No new permission,
no network, no new dependency.
