# Fix "Open with" showing "Page Not Found"

**Status:** completed

## The issue

When another app (a file manager, a chat app, a camera) asks Android to open a
photo or video with Drishya, Drishya shows go_router's built-in "Page Not Found"
screen. It happens when Drishya starts fresh and when it is already open.

### Why it happens

Since Flutter 3.27, Flutter's Android deep-link support is on by default. When
an intent with a data address arrives, Flutter takes the **path** of that
address and gives it to the router as a page address. For example:

- intent data: `content://media/external/images/media/123`
- route Flutter sends to go_router: `/external/images/media/123`

No route matches, so go_router shows its default error page. This happens at
launch (the first route) and in `onNewIntent` (Flutter pushes a new route).

The app's own "open with" code (`IntentChannelHandler` in Kotlin,
`MediaIntentController` in Dart) already reads the same intent and opens the
viewer. So two systems handle one intent, and Flutter's one wins with an error.

### A security point found on the way

Because Flutter copies the path of *any* incoming address into the router, an
app could craft an address such as `content://anything/sync/receive` with type
`image/*` and open Drishya straight on a screen it chose (for example the
transfer screen, which starts the local listener). `docs/security.md` says
"open with" links "only open the viewer". Today that is not fully true. The
fix below makes it true.

## The fix

### Part A — stop the wrong path (the actual bug)

1. **Turn off Flutter deep linking** in the manifest, inside `MainActivity`:
   `<meta-data android:name="flutter_deeplinking_enabled" android:value="false" />`.
   Drishya has no real deep links (no web links, no custom scheme), so nothing
   is lost. The app's own channel then becomes the only handler of "open with".
2. **Safety net in the router:** add `onException` to `appRouter`, so any
   address that matches no route goes to the timeline instead of the raw
   "Page Not Found" page. No new text strings are needed.

### Part B — make it better than other galleries

3. **Open the real gallery item, not a lonely copy.** Today, a link from a
   file manager (`content://com.android.externalstorage.documents/...`) never
   matches the database, so the viewer shows that one file alone. In Kotlin,
   try to turn the link into its MediaStore id:
   - `content://media/...` → read the id from the address;
   - document links → `MediaStore.getMediaUri(...)` (Android 10+), then the id;
   - `file://` → already looked up by path in Dart.
   Send it to Dart as an extra field `mediaStoreId`. Dart looks it up first.
   When found, the viewer opens it inside the timeline, so the user can swipe
   to the photos around it, favourite it, edit it, add notes, and so on.
   When not found, it falls back to today's single-file view.
4. **Back goes back to the app that asked** (like Google Photos), but only when
   Drishya was started fresh by "Open with". Pressing back on that viewer
   closes Drishya and returns to the file manager. If Drishya was already open,
   back returns to where the user was, as today.
5. **Videos** use the same path, so steps 1–4 fix video "Open with" too. Both
   are tested.

## Files to change

| File | Change |
|------|--------|
| `android/app/src/main/AndroidManifest.xml` | Add `flutter_deeplinking_enabled = false` meta-data with a comment |
| `lib/core/routing/app_router.dart` | Add `onException` that goes to the timeline |
| `android/app/src/main/kotlin/in/sreerajp/imgvidgal/tools/IntentChannelHandler.kt` | Add `mediaStoreId` to the intent data (step 3) |
| `lib/services/intent/media_intent_service.dart` | Read `mediaStoreId`; look up by id first |
| `lib/providers/media_intent_providers.dart` | Remember "started fresh by Open with" for the launch link |
| `lib/screens/viewer/media_viewer_screen.dart` | On back, when started fresh by Open with, leave the app (`SystemNavigator.pop`) |
| `test/core/routing/unknown_route_test.dart` (new) | A `content://`-style path lands on the timeline |
| `test/services/intent/media_intent_service_test.dart` | `mediaStoreId` parsing and lookup order |
| `test/providers/media_intent_controller_test.dart` | Launch link vs. later link flag |
| `docs/security.md` | Note deep linking is off and why; fix the "only open the viewer" line |
| `docs/architecture.md` | One line on how "open with" reaches the viewer |

No ARB (text) changes. No new package. No new permission.

## Security impact

Smaller attack surface. Turning off Flutter deep linking stops other apps from
choosing which screen of Drishya opens. `IncomingUriRules` still checks every
link first; the new `mediaStoreId` is only a lookup key inside the app's own
database and is never used to open a file directly.

## Testing

- `flutter analyze`, `flutter test`, `dart format .`
- On a device (dev flavor), by the user:
  1. Drishya closed → file manager → photo → Open with Drishya → viewer opens;
     swipe works for a gallery photo; back returns to the file manager.
  2. Drishya open on another screen → repeat → viewer opens; back returns to
     that screen.
  3. Same two for a video.
  4. A file outside MediaStore (for example inside a zip viewer or chat app)
     → opens alone, no error.
- Then `android\gradlew --stop` and check no Gradle/Kotlin daemon is left.
