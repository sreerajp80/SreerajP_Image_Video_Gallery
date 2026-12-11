# Change log: fix "Open with" showing "Page Not Found"

Implements plan: `plans/20261210_201343_open-with-page-not-found.md` (Part A and Part B).

## What was wrong

Since Flutter 3.27, Flutter's Android deep linking is on by default. It took the path of
every "Open with" address (for example `content://media/external/images/media/123` became
`/external/images/media/123`) and gave it to go_router, which showed its built-in
"Page Not Found" page. This happened at launch and when the app was already open.
The same behaviour let a crafted link open any screen of the app.

## What changed

### Part A — the bug

- `android/app/src/main/AndroidManifest.xml`: added
  `flutter_deeplinking_enabled = false` meta-data to `MainActivity`, with a comment on why.
  "Open with" is now handled only by the app's own `intents` channel.
- `lib/core/routing/app_router.dart`: new `goHomeOnUnknownRoute`, set as
  `appRouter.onException`. Any address that matches no route goes to the timeline instead
  of the English-only error page.

### Part B — better than other galleries

- `android/.../tools/IntentChannelHandler.kt`: the intent data now carries `mediaStoreId`.
  It is read from a `content://media/<volume>/<images|video|file>/media/<id>` address, or
  found with `MediaStore.getMediaUri` for a file manager link on Android 10+. The address
  shape is checked, so photo picker links (`content://media/picker/...`) are not misread.
- `lib/services/intent/media_intent_service.dart`: `MediaIntentData.mediaStoreId`, accepted
  only as a plain positive number. `resolveMediaItem` looks it up first, so the viewer opens
  the real gallery item inside the timeline (swipe, favourite, edit, notes all work). When it
  is not indexed, the old lookups and the single-file fallback still apply.
- `lib/providers/media_intent_providers.dart`: new `OpenWithLaunchController` /
  `openWithLaunchProvider`, holding the viewer id opened by the launch link.
  `MediaIntentController.handle` takes `isLaunch`; only the launch link sets the flag.
- `lib/screens/viewer/media_viewer_screen.dart`: a `PopScope` on the viewer. When it is the
  viewer a fresh "Open with" launch opened, back (system back, swipe-down close) pops the
  viewer, clears the flag, and leaves the app with `SystemNavigator.pop`, so the user returns
  to the app that asked. When the app was already open, back works as before.
- `lib/widgets/viewer/viewer_app_bar.dart` (not listed in the plan): the back arrow now calls
  `maybePop` instead of `pop`, so it goes through the same `PopScope`. Without this, the arrow
  would have skipped the new behaviour.

### Tests

- `test/core/routing/unknown_route_test.dart` (new): a MediaStore-style path at launch and a
  file-manager-style path later both land on the timeline; a real route still works.
- `test/services/intent/media_intent_service_test.dart`: `mediaStoreId` parsing (good and bad
  values), lookup by id, and fallback when the id is not indexed.
- `test/providers/media_intent_controller_test.dart`: only the launch link is marked; a failed
  launch link is not; the flag sets and clears.

### Docs

- `docs/security.md`: the deep-links row and the "Links from other apps" note now say deep
  linking is off and why, and how `mediaStoreId` is limited.
- `docs/architecture.md`: the deep-link note describes the full "Open with" path.

## Security impact

Smaller attack surface. Other apps can no longer choose which screen opens. `IncomingUriRules`
still checks every link first. `mediaStoreId` is only a database key, never used to open a file.

## Checks

- `dart format`: clean (one file reformatted).
- `flutter analyze`: no issues.
- `flutter test`: all 2754 tests passed.
- Not done yet: a Gradle build (the Kotlin change is not compiled yet) and the on-device
  checks listed in the plan. The user runs these.
