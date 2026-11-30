import 'package:material_ui/material_ui.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';

/// A mute button and a phone-volume slider, shared by the gallery player and
/// the vault player.
///
/// It holds no state and talks to no service: it draws what it is given and
/// calls back. The slider is the phone's media volume, so it still works on a
/// phone whose volume buttons are broken. Mute is separate and only silences
/// the clip.
class VideoVolumeControls extends StatelessWidget {
  /// Whether the clip's sound is off.
  final bool isMuted;

  /// The phone's media volume, from 0.0 to 1.0.
  final double volume;

  /// Whether the controls can be used yet.
  final bool enabled;

  final VoidCallback onToggleMute;
  final ValueChanged<double> onVolumeChanged;

  /// Widest the slider grows, so the row still fits a small phone.
  static const double sliderWidth = 120;

  const VideoVolumeControls({
    super.key,
    required this.isMuted,
    required this.volume,
    required this.onToggleMute,
    required this.onVolumeChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final silent = isMuted || volume <= 0;
    final safeVolume = volume.isNaN ? 0.0 : volume.clamp(0.0, 1.0);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          onPressed: enabled ? onToggleMute : null,
          icon: Icon(
            silent ? Icons.volume_off_outlined : Icons.volume_up_outlined,
          ),
          color: isMuted ? Colors.lightBlueAccent : Colors.white,
          tooltip: isMuted ? l10n.tooltipUnmute : l10n.tooltipMute,
        ),
        Flexible(
          child: SizedBox(
            width: sliderWidth,
            child: Semantics(
              label: l10n.tooltipVolume,
              child: Slider(
                value: safeVolume,
                onChanged: enabled ? onVolumeChanged : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
