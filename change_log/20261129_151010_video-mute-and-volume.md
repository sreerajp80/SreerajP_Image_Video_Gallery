# Change log: video mute button, "start muted" setting, on-screen phone volume

Implements plan: `plans/20261129_151010_video-mute-and-volume.md`

## Why

A user asked for three things: a mute button, a way to start videos muted (so a clip opened by
mistake in public does not play out loud), and on-screen volume control for phones with broken
volume buttons. Before this change the player had no mute, always started with sound, and the
right-side drag only changed the clip's own volume, which can never go above the phone's volume.

## What changed

### Setting
- `lib/models/settings/app_settings.dart`: new `startVideosMuted` (default off), saved in the
  settings file, with a safe fallback for a bad value.
- `lib/providers/settings_providers.dart`: new `setStartVideosMuted`.
- `lib/screens/settings/privacy_settings_screen.dart`: new "Start videos muted" switch.

### Player logic (providers layer)
- `lib/models/playback_state.dart`: new `isMuted`.
- `lib/providers/viewer_providers.dart`:
  - `VideoPlaybackController.initialize` takes `startMuted` and mutes before the first frame.
  - New `setMuted` (clip volume 0 or 1; phone volume untouched). The old clip-level
    `setVolume` is removed; nothing else used it.
  - New `VideoMuteController` / `videoMuteProvider`: one mute choice per viewer visit, started
    from the setting. Turning the volume up while muted unmutes.
  - New `MediaVolumeController` / `mediaVolumeProvider`: reads and sets the phone's media volume
    through the existing `ScreenSettingsService`. Failures are logged and swallowed.

### UI
- New `lib/widgets/viewer/video_volume_controls.dart`: mute button + phone-volume slider, shared.
- `lib/widgets/viewer/video_controls_bar.dart`: shows it next to repeat and speed.
- `lib/widgets/viewer/video_player_view.dart`: starts muted per the choice, follows the mute
  button, right-side drag now sets the phone volume, slider re-reads the phone volume each time
  the controls appear.
- `lib/screens/viewer/media_viewer_screen.dart`: keeps the mute choice alive for the whole visit,
  so it carries across swipes even with photos in between.
- `lib/screens/vault/vault_viewer_screen.dart`: vault player starts muted per the setting and
  has the same mute button and slider.

### Strings
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb`: `tooltipMute`, `tooltipUnmute`,
  `tooltipVolume`, `labelStartVideosMuted`, `descStartVideosMuted`; `helpTopicViewerSteps`
  now mentions the mute button and phone volume. **The new Sanskrit text needs the owner's
  review.**

### Tests
- `test/models/settings/app_settings_test.dart`, `test/providers/settings_providers_test.dart`:
  new setting.
- `test/providers/viewer_providers_test.dart`: mute choice, unmute on volume up, setting change
  does not reset an open viewer, controller remembers mute before load.
- New `test/providers/media_volume_controller_test.dart` and
  `test/widgets/viewer/video_volume_controls_test.dart`.

### Docs
- `docs/architecture.md`: `playback` channel line mentions the new providers.

## Not changed
- No Kotlin, manifest, permission or dependency change.
- Known limit: the slider does not follow the hardware buttons live while the controls are on
  screen; it re-reads when they appear again.

## Checks
- `dart format`: done. `flutter analyze`: no issues.
- `flutter test`: all 2,634 tests pass.
- Extra file, agreed with the owner during the work:
  `test/services/sync/phone_move_data_service_test.dart` now allows `startVideosMuted` in the
  settings that move to a new phone. It is a personal preference, like theme, not something
  that belongs to one phone.
- Not yet tried on a real phone.
