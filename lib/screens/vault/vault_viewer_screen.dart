import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/vault_item.dart';
import 'package:in_sreerajp_imgvidgal/providers/vault_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/viewer_providers.dart';
import 'package:in_sreerajp_imgvidgal/widgets/vault/secure_screen.dart';
import 'package:in_sreerajp_imgvidgal/widgets/vault/vault_auto_lock_scope.dart';
import 'package:in_sreerajp_imgvidgal/widgets/viewer/video_volume_controls.dart';
import 'package:video_player/video_player.dart';

/// Shows one item from inside the vault.
///
/// A picture is decrypted into memory and drawn from there, so no readable
/// copy of it ever exists on disk.
///
/// A video cannot be played from memory by the platform player, so it is
/// decrypted into a working file inside the app-private vault directory —
/// not the public cache, not the temporary directory — and that file is
/// shredded when this screen is disposed. If the app is killed before that can
/// happen, the sweep on the next vault unlock shreds it instead. This is the
/// one place vault content touches disk in the clear, and it is bounded on
/// both sides.
class VaultViewerScreen extends ConsumerStatefulWidget {
  /// Id of the vault record to show.
  final String itemId;

  const VaultViewerScreen({super.key, required this.itemId});

  @override
  ConsumerState<VaultViewerScreen> createState() => _VaultViewerScreenState();
}

class _VaultViewerScreenState extends ConsumerState<VaultViewerScreen> {
  VaultItem? _item;
  Uint8List? _imageBytes;
  VideoPlayerController? _videoController;

  /// Path of the decrypted working file, while one exists.
  String? _workingPath;

  bool _loading = true;
  String? _errorKey;

  /// Read once here, so `dispose` never has to reach for `ref`.
  late final VaultViewerActions _actions;

  @override
  void initState() {
    super.initState();
    _actions = ref.read(vaultViewerActionsProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    // Order matters: the player has to let go of the file before it is
    // overwritten, and the shred has to be started even though dispose cannot
    // wait for it.
    _videoController?.dispose();
    _shredWorkingFile();
    super.dispose();
  }

  /// Shreds the decrypted working file, if there is one.
  ///
  /// Deliberately not awaited: `dispose` cannot be asynchronous. The actions
  /// object was read in `initState`, so the call survives this screen, and
  /// the sweep on the next unlock is the backstop if it does not finish.
  void _shredWorkingFile() {
    final path = _workingPath;
    if (path == null) return;
    _workingPath = null;
    _actions.discardWorkingFile(path);
  }

  Future<void> _load() async {
    try {
      final opened = await _actions.open(widget.itemId);
      if (opened == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _errorKey = _errorMissing;
          });
        }
        return;
      }

      final workingPath = opened.videoWorkingPath;
      if (workingPath != null) {
        await _startVideo(opened.item, workingPath);
      } else {
        if (!mounted) return;
        setState(() {
          _item = opened.item;
          _imageBytes = opened.imageBytes;
          _loading = false;
        });
      }
    } on VaultException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorKey = error.code == 'payload_tampered'
            ? _errorTampered
            : _errorMissing;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorKey = _errorMissing;
      });
    }
  }

  Future<void> _startVideo(VaultItem item, String path) async {
    _workingPath = path;
    if (!mounted) {
      // The screen went while the clip was being decrypted.
      _shredWorkingFile();
      return;
    }

    // Falls back to the platform-view player on phones whose decoder cannot
    // draw into the normal texture (see VideoControllerOpener).
    final VideoPlayerController controller;
    try {
      controller = await ref.read(videoControllerOpenerProvider).openFile(path);
    } catch (_) {
      // Neither player could start this clip. The decrypted copy goes at
      // once rather than waiting for the screen to close.
      _shredWorkingFile();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorKey = _errorMissing;
      });
      return;
    }
    if (!mounted) {
      // The screen went while the clip was opening. Clean up rather than
      // leaving a decrypted file behind.
      await controller.dispose();
      _shredWorkingFile();
      return;
    }

    await controller.setLooping(false);
    // Muted before the first frame when "Start videos muted" is on, so no
    // sound plays even for a moment.
    if (ref.read(videoMuteProvider)) await controller.setVolume(0);
    if (!mounted) {
      await controller.dispose();
      _shredWorkingFile();
      return;
    }
    setState(() {
      _item = item;
      _videoController = controller;
      _loading = false;
    });
    await controller.play();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Only open or shut matters here; every touch also changes the lock
    // state, and the viewer must not rebuild for that.
    final unlocked = ref.watch(
      vaultLockControllerProvider.select((lock) => lock.isUnlocked),
    );

    // The vault locked underneath this screen. Everything decrypted goes with
    // it, and the gate is what the user is left looking at. Nothing is drawn
    // in the frame before the pop, so the photo is never shown while shut.
    if (!unlocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return const SecureScreen(child: Scaffold(backgroundColor: Colors.black));
    }

    return SecureScreen(
      child: VaultAutoLockScope(
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(_item?.originalFilename ?? l10n.titleVault),
          ),
          body: Center(child: _buildBody(l10n)),
        ),
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    if (_loading) return const CircularProgressIndicator();

    final errorKey = _errorKey;
    if (errorKey != null) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          errorKey == _errorTampered
              ? l10n.bodyVaultViewerTampered
              : l10n.errorVaultViewerFailed,
          style: const TextStyle(color: Colors.white70),
          textAlign: TextAlign.center,
        ),
      );
    }

    final controller = _videoController;
    if (controller != null) {
      return _VaultVideoView(controller: controller);
    }

    final bytes = _imageBytes;
    if (bytes != null) {
      return InteractiveViewer(
        maxScale: 8,
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Text(
            l10n.errorVaultViewerFailed,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      );
    }

    return Text(
      l10n.errorVaultViewerFailed,
      style: const TextStyle(color: Colors.white70),
    );
  }

  static const String _errorMissing = 'missing';
  static const String _errorTampered = 'tampered';
}

/// The clip, with a play control, a seek bar, and the shared mute button
/// and phone-volume slider.
///
/// Deliberately simple. The full player with its gestures and speed control
/// belongs to the gallery viewer; putting it here would mean threading a vault
/// working file through providers meant for indexed media, and every one of
/// those paths is one more place a decrypted path could be held onto.
class _VaultVideoView extends ConsumerStatefulWidget {
  final VideoPlayerController controller;

  const _VaultVideoView({required this.controller});

  @override
  ConsumerState<_VaultVideoView> createState() => _VaultVideoViewState();
}

class _VaultVideoViewState extends ConsumerState<_VaultVideoView> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(mediaVolumeProvider.notifier).refresh();
    });
  }

  Future<void> _changeVolume(double value) async {
    ref.read(videoMuteProvider.notifier).onVolumeChanged(value);
    await ref.read(mediaVolumeProvider.notifier).setVolume(value);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = widget.controller;
    final value = controller.value;
    final muted = ref.watch(videoMuteProvider);
    final phoneVolume = ref.watch(mediaVolumeProvider);

    // Only the clip's own volume follows mute; the phone volume is the slider.
    ref.listen<bool>(videoMuteProvider, (_, isMuted) {
      controller.setVolume(isMuted ? 0 : 1);
    });

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        AspectRatio(
          aspectRatio: value.aspectRatio == 0 ? 16 / 9 : value.aspectRatio,
          child: VideoPlayer(controller),
        ),
        VideoProgressIndicator(controller, allowScrubbing: true),
        IconButton(
          iconSize: 42,
          color: Colors.white,
          tooltip: value.isPlaying ? l10n.actionPause : l10n.actionPlay,
          onPressed: () =>
              value.isPlaying ? controller.pause() : controller.play(),
          icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
        ),
        VideoVolumeControls(
          isMuted: muted,
          volume: phoneVolume,
          enabled: value.isInitialized,
          onToggleMute: ref.read(videoMuteProvider.notifier).toggle,
          onVolumeChanged: _changeVolume,
        ),
      ],
    );
  }
}
