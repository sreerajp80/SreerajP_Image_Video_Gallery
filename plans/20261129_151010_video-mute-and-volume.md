# Video mute button, "start muted" setting, and on-screen phone volume

**Status:** completed

## The issue

A user sent three requests:

1. Add a mute button to the video player.
2. Let videos start muted, so a video opened by mistake in public does not play out loud.
3. Let people change the volume from the screen, for phones with broken volume buttons.

What the app does today:

- There is no mute button in the gallery player or the vault player.
- Every video starts with sound.
- A vertical drag on the right side of the gallery player changes the **clip's own volume**
  (`VideoPlayerController.setVolume`). That only goes from 0% up to the phone's current media
  volume. It can never make the phone louder, so it does not help someone whose volume buttons
  are broken.
- The Android side already has `getVolume` / `setVolume` for the phone's media volume
  (`PlaybackChannelHandler.kt`, `ScreenSettingsService`). Nothing in Dart calls them yet.
- The vault player has only play/pause and a seek bar.

## Decisions (agreed with the owner)

- "Start videos muted" is a **setting**, not always on.
- The volume drag and the new volume slider change the **phone's media volume**.
- The **vault player** gets the same controls.

My own choices inside that (open to change):

- **Mute is not the phone volume.** Mute sets the clip's own volume to 0. Phone volume stays
  where it is. If mute turned the phone volume to 0, it would also silence music in other apps
  and forget the level the user had. The clip's own volume stays at 100% otherwise.
- **Mute carries across swipes.** If you mute (or start muted) and swipe to the next video, it
  stays muted until you unmute. Each time the viewer is opened again, it starts from the setting.
- **Turning the volume up unmutes.** Dragging or sliding the volume up while muted also unmutes,
  as most players do. Otherwise the user turns it up and hears nothing.
- **Setting default is off**, so nobody sees a change they did not ask for. Honest note: for the
  "in public" case, "on" by default would protect more people. I lean to "off" but it is a
  one-line change if you prefer "on".
- **Setting lives in Settings → Privacy**, because the reason for it is "do not play out loud
  around others". No new settings screen.
- **Known limit:** the slider reads the phone volume when the controls appear and after each
  change. If the user presses the hardware buttons while the controls are on screen, the slider
  will not move until the controls are shown again. A live listener would need new Kotlin code
  (a `ContentObserver`); I leave that out to keep the change small.

## Files to change

| File | Change |
|------|--------|
| `lib/models/settings/app_settings.dart` | New field `startVideosMuted` (default `false`), in `copyWith`, `toJson`, `fromJson`, `==`, `hashCode` |
| `lib/providers/settings_providers.dart` | New `setStartVideosMuted(bool)` |
| `lib/screens/settings/privacy_settings_screen.dart` | New switch "Start videos muted" |
| `lib/models/playback_state.dart` | New `isMuted` field |
| `lib/providers/viewer_providers.dart` | `VideoPlaybackController.initialize` takes `startMuted`; new `setMuted(bool)`. New `viewerMutedProvider` (one mute choice per viewer visit). New `MediaVolumeController` + `mediaVolumeProvider` that reads and sets the phone's media volume through `ScreenSettingsService` |
| `lib/widgets/viewer/video_volume_controls.dart` (new) | Small shared widget: mute/unmute icon button + compact phone-volume slider. Used by both players |
| `lib/widgets/viewer/video_controls_bar.dart` | Add the volume controls to the third row (next to repeat and speed) |
| `lib/widgets/viewer/video_player_view.dart` | Pass the mute choice to `initialize`; right-side drag now sets phone volume; wire the new controls |
| `lib/screens/vault/vault_viewer_screen.dart` | Start muted per setting; add the shared volume controls under the seek bar |
| `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` | New keys: `tooltipMute`, `tooltipUnmute`, `tooltipVolume`, `labelStartVideosMuted`, `descStartVideosMuted`. Update `helpTopicViewerSteps` to mention the mute button and that the right-side drag changes phone volume |
| `test/models/settings/app_settings_test.dart` | New field round-trip and bad-value fallback |
| `test/providers/settings_providers_test.dart` | New setter saves the value |
| `test/providers/viewer_providers_test.dart` | Starts muted, mute/unmute, volume-up unmutes, mute survives swipe |
| `test/providers/media_volume_controller_test.dart` (new) | Reads and sets phone volume through a fake `ScreenSettingsService`; clamps; a failing platform call does not throw |
| `test/widgets/viewer/video_volume_controls_test.dart` (new) | Icon and tooltip change with mute state; slider calls back |
| `docs/architecture.md` | One line: phone volume now used by the viewer and vault player |

No Kotlin change. No manifest change. No new package.

## Plan for the fix

1. Add `startVideosMuted` to `AppSettings`, the notifier, and the Privacy screen.
2. Add `isMuted` to `PlaybackState`. In `VideoPlaybackController`, `setMuted(true)` sets clip
   volume to 0, `setMuted(false)` sets it back to 1.0. `initialize(startMuted: …)` applies it
   before `play()`, so not even a short burst of sound plays.
3. Add `viewerMutedProvider`: starts from the setting when the viewer opens, kept while the
   viewer is open, so the next clip uses the same choice.
4. Add `MediaVolumeController` (providers layer) over `ScreenSettingsService.getVolume/setVolume`.
   Widgets never call the platform channel.
5. Build `VideoVolumeControls` and put it in the gallery controls bar and the vault player.
6. Change the right-side drag to set phone volume; volume going above 0 while muted unmutes.
7. Add the strings in all three languages. The Sanskrit text needs your review (G9 rule).
8. Write the tests, run `flutter gen-l10n`, `dart format .`, `flutter analyze`, `flutter test`.
9. Write the change log.

## Security impact

Uses the existing `playback` platform channel to set the phone's media stream volume. That
needs no Android permission and the Kotlin side already catches the `SecurityException` some
phones throw in Do Not Disturb. No new permission, no manifest change, no network, no new
dependency. The vault player still holds only its own controller; no decrypted path goes into
any provider.
