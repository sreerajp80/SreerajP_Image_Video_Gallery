import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/playback_state.dart';
import 'package:in_sreerajp_imgvidgal/providers/viewer_providers.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/video/video_gesture_service.dart';
import 'package:in_sreerajp_imgvidgal/widgets/viewer/gesture_hud.dart';
import 'package:in_sreerajp_imgvidgal/widgets/viewer/video_controls_bar.dart';
import 'package:video_player/video_player.dart';

/// One video page of the fullscreen viewer.
///
/// The clip itself is driven by `VideoPlaybackController` through Riverpod, so
/// this widget only draws the surface, reads gestures, and forwards them. The
/// meaning of a gesture is decided by `VideoGestureService`, never here.
class VideoPlayerView extends ConsumerStatefulWidget {
  final MediaItem item;

  /// Whether this page is the one the user is looking at.
  ///
  /// A page that scrolls out of view pauses itself, so swiping away from a
  /// clip never leaves audio playing behind.
  final bool isActive;

  /// Whether the viewer chrome (app bar and controls) is visible.
  final bool showControls;

  /// Called on a single tap, which shows or hides the chrome.
  final VoidCallback onTap;

  const VideoPlayerView({
    super.key,
    required this.item,
    required this.isActive,
    required this.showControls,
    required this.onTap,
  });

  @override
  ConsumerState<VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends ConsumerState<VideoPlayerView> {
  /// What the active gesture is doing, or none when nothing is running.
  VideoGestureKind _gestureKind = VideoGestureKind.none;

  /// Where the current drag started, used to pick brightness or volume.
  Offset _dragStart = Offset.zero;

  /// Brightness or volume being changed, shown by the HUD.
  double _gestureLevel = 0;

  /// Where the last double tap moved the playhead, shown by the HUD.
  Duration _seekTarget = Duration.zero;

  /// Where the second tap of a double tap landed.
  Offset _doubleTapPosition = Offset.zero;

  /// Hides the skip indicator a moment after a double tap.
  Timer? _seekHudTimer;

  /// Held in fields because `dispose` may no longer read providers.
  late final Future<void> Function(bool keepOn) _setKeepScreenOn;
  late final Future<double> Function() _getBrightness;
  late final Future<void> Function(double value) _setBrightness;

  @override
  void initState() {
    super.initState();
    final screenSettings = ref.read(screenSettingsServiceProvider);
    _setKeepScreenOn = screenSettings.setKeepScreenOn;
    _getBrightness = screenSettings.getBrightness;
    _setBrightness = screenSettings.setBrightness;
    // The provider is read after the first frame so the notifier exists before
    // anything asks it to load.
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  @override
  void didUpdateWidget(VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive) {
      _notifier.pause();
      _setKeepScreenOn(false);
    }
    // The hardware buttons may have moved the phone volume while the controls
    // were hidden, so the slider reads it again each time they appear.
    if (!oldWidget.showControls && widget.showControls) {
      _volume.refresh();
    }
  }

  @override
  void dispose() {
    _seekHudTimer?.cancel();
    // The screen may sleep again as soon as this clip goes away.
    _setKeepScreenOn(false);
    super.dispose();
  }

  VideoPlaybackController get _notifier =>
      ref.read(videoPlaybackControllerProvider(widget.item).notifier);

  MediaVolumeController get _volume => ref.read(mediaVolumeProvider.notifier);

  VideoMuteController get _mute => ref.read(videoMuteProvider.notifier);

  /// Sets the phone volume from the slider or the drag.
  Future<void> _changeVolume(double value) async {
    _mute.onVolumeChanged(value);
    await _volume.setVolume(value);
  }

  Future<void> _initialize() async {
    if (!mounted) return;
    await _notifier.initialize(
      autoPlay: widget.isActive,
      startMuted: ref.read(videoMuteProvider),
    );
    if (!mounted) return;
    await _volume.refresh();
    if (!mounted) return;
    await _setKeepScreenOn(true);
  }

  void _onDragStart(DragStartDetails details) {
    _seekHudTimer?.cancel();
    _dragStart = details.localPosition;
    _gestureKind = VideoGestureKind.none;
  }

  /// A vertical drag changes brightness (left half) or volume (right half).
  ///
  /// Only vertical drags are read here. A sideways drag is left to the page
  /// view, so the user can swipe to the next item while a clip is open.
  Future<void> _onDragUpdate(DragUpdateDetails details) async {
    final size = context.size;
    if (size == null) return;

    final gestures = ref.read(videoGestureServiceProvider);

    // Where the drag started decides what the whole drag does, so it does not
    // flip between brightness and volume halfway through.
    if (_gestureKind == VideoGestureKind.none) {
      final kind = gestures.classify(
        startPosition: _dragStart,
        surfaceSize: size,
      );
      if (kind == VideoGestureKind.none) return;

      _gestureKind = kind;
      switch (kind) {
        case VideoGestureKind.brightness:
          _gestureLevel = await _getBrightness();
        case VideoGestureKind.volume:
          _gestureLevel = await _volume.refresh();
        case VideoGestureKind.none:
        case VideoGestureKind.seekForward:
        case VideoGestureKind.seekBackward:
          return;
      }
      if (!mounted) return;
    }

    final next = gestures.applyLevelDrag(
      currentLevel: _gestureLevel,
      deltaY: details.delta.dy,
    );
    switch (_gestureKind) {
      case VideoGestureKind.brightness:
        await _setBrightness(next);
      case VideoGestureKind.volume:
        await _changeVolume(next);
      case VideoGestureKind.none:
      case VideoGestureKind.seekForward:
      case VideoGestureKind.seekBackward:
        return;
    }
    if (mounted) setState(() => _gestureLevel = next);
  }

  void _onDragEnd(DragEndDetails details) {
    if (mounted) setState(() => _gestureKind = VideoGestureKind.none);
  }

  void _onDoubleTapDown(TapDownDetails details) {
    _doubleTapPosition = details.localPosition;
  }

  /// Double tap on the right half skips forward, on the left half skips back.
  Future<void> _onDoubleTap() async {
    final size = context.size;
    if (size == null) return;

    final gestures = ref.read(videoGestureServiceProvider);
    final state = ref.read(videoPlaybackControllerProvider(widget.item));
    if (!state.isReady) return;

    final kind = gestures.doubleTapKind(
      tapX: _doubleTapPosition.dx,
      surfaceWidth: size.width,
    );
    if (kind == VideoGestureKind.none) return;

    final target = gestures.doubleTapSeek(
      kind: kind,
      position: state.position,
      duration: state.duration,
    );

    _seekHudTimer?.cancel();
    setState(() {
      _gestureKind = kind;
      _seekTarget = target;
    });
    _seekHudTimer = Timer(
      const Duration(milliseconds: AppConstants.videoSeekHudMs),
      () {
        if (mounted) setState(() => _gestureKind = VideoGestureKind.none);
      },
    );

    await _notifier.seekTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(videoPlaybackControllerProvider(widget.item));
    final controller = ref
        .watch(videoPlaybackControllerProvider(widget.item).notifier)
        .controller;
    final frameStep = ref.watch(frameStepServiceProvider);
    final gestures = ref.watch(videoGestureServiceProvider);
    final phoneVolume = ref.watch(mediaVolumeProvider);

    // One mute choice covers every clip in the viewer, so a clip already on
    // screen follows the button as soon as it changes.
    ref.listen<bool>(
      videoMuteProvider,
      (_, muted) => _notifier.setMuted(muted),
    );

    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: _onDoubleTapDown,
      onDoubleTap: _onDoubleTap,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(child: _surface(state, controller, l10n)),

            if (state.isBuffering && !state.hasError)
              const Center(child: CircularProgressIndicator()),

            GestureHud(
              kind: _gestureKind,
              level: _gestureLevel,
              seekLabel:
                  '${gestures.formatDuration(_seekTarget)} / '
                  '${gestures.formatDuration(state.duration)}',
            ),

            if (widget.showControls && !state.hasError)
              Align(
                alignment: Alignment.bottomCenter,
                child: VideoControlsBar(
                  state: state,
                  onTogglePlay: _notifier.togglePlay,
                  onStepForward: _notifier.stepForward,
                  onStepBackward: _notifier.stepBackward,
                  onSkipForward: () => _notifier.seekTo(
                    frameStep.skipForward(
                      position: state.position,
                      duration: state.duration,
                    ),
                  ),
                  onSkipBackward: () => _notifier.seekTo(
                    frameStep.skipBackward(
                      position: state.position,
                      duration: state.duration,
                    ),
                  ),
                  onToggleLoop: _notifier.toggleLooping,
                  onSpeedSelected: _notifier.setSpeed,
                  onSeek: _notifier.seekTo,
                  phoneVolume: phoneVolume,
                  onToggleMute: _mute.toggle,
                  onVolumeChanged: _changeVolume,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The video surface, a loading spinner, or a friendly failure message.
  Widget _surface(
    PlaybackState state,
    VideoPlayerController? controller,
    AppLocalizations l10n,
  ) {
    if (state.hasError) {
      return _PlaybackErrorMessage(
        message: state.error == PlaybackError.unsupportedFormat
            ? l10n.bodyVideoFormatUnsupported
            : l10n.bodyVideoCannotPlay,
      );
    }

    if (!state.isInitialized || controller == null) {
      return const CircularProgressIndicator();
    }

    return AspectRatio(
      aspectRatio: controller.value.aspectRatio,
      child: VideoPlayer(controller),
    );
  }
}

/// Message shown when a clip cannot be played at all.
class _PlaybackErrorMessage extends StatelessWidget {
  final String message;

  const _PlaybackErrorMessage({required this.message});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.videocam_off_outlined,
          size: 48,
          color: Colors.white70,
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      ],
    );
  }
}
