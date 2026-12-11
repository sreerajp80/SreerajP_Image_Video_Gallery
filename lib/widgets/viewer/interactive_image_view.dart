import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/viewer_providers.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/viewer/viewer_transform_service.dart';

/// One zoomable, pannable, rotatable image page of the fullscreen viewer.
///
/// It draws the cached thumbnail first and swaps in the original bytes once
/// they arrive, so a page never opens blank. Files that cannot be read at full
/// size simply stay on the thumbnail, and a file that cannot be decoded at all
/// shows a message rather than throwing.
class InteractiveImageView extends ConsumerStatefulWidget {
  final MediaItem item;

  /// Rotation preview in degrees, one of 0, 90, 180, or 270.
  final int rotationDegrees;

  /// Called whenever the zoom level changes.
  ///
  /// The viewer uses it to decide whether paging and swipe-to-dismiss are
  /// allowed, because both are only safe while the image is fitted.
  final ValueChanged<double> onScaleChanged;

  /// Called on a single tap, which shows or hides the viewer chrome.
  final VoidCallback onTap;

  /// Called when a multi-pointer interaction starts.
  final VoidCallback? onInteractionStart;

  /// Called when a multi-pointer interaction ends.
  final VoidCallback? onInteractionEnd;

  const InteractiveImageView({
    super.key,
    required this.item,
    required this.rotationDegrees,
    required this.onScaleChanged,
    required this.onTap,
    this.onInteractionStart,
    this.onInteractionEnd,
  });

  @override
  ConsumerState<InteractiveImageView> createState() =>
      _InteractiveImageViewState();
}

class _InteractiveImageViewState extends ConsumerState<InteractiveImageView>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformationController =
      TransformationController();

  late final AnimationController _zoomAnimationController;
  Animation<Matrix4>? _zoomAnimation;

  /// Where the last double tap landed, used as the zoom focal point.
  Offset _doubleTapPosition = Offset.zero;

  /// Whether the photo is zoomed in past its fitted size.
  bool _isZoomed = false;

  /// Pan start distance given to the zoom widget while the photo is fitted.
  ///
  /// The zoom widget sits inside the page swiper and sees every touch event
  /// first. A quick flick can pass both widgets' start distances in a single
  /// event, and the one that looks first (the zoom widget) then wins, so the
  /// page never turns. A fitted photo has nothing to pan, so the zoom widget
  /// is told to wait practically forever for a one-finger move. A pinch is
  /// still accepted, because it is judged by the change in finger spread, not
  /// by distance moved.
  static const double _fittedTouchSlop = 100000;

  @override
  void initState() {
    super.initState();
    _zoomAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_applyZoomAnimation);
    _transformationController.addListener(_reportScale);
  }

  @override
  void didUpdateWidget(InteractiveImageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rotationDegrees != widget.rotationDegrees) {
      _transformationController.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _transformationController.removeListener(_reportScale);
    _zoomAnimationController.removeListener(_applyZoomAnimation);
    _zoomAnimationController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  void _reportScale() {
    final service = ref.read(viewerTransformServiceProvider);
    final scale = service.scaleOf(_transformationController.value);
    final zoomed = scale > 1.0001;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
    widget.onScaleChanged(scale);
  }

  void _applyZoomAnimation() {
    final animation = _zoomAnimation;
    if (animation == null) return;
    _transformationController.value = animation.value;
  }

  void _onDoubleTapDown(TapDownDetails details) {
    _doubleTapPosition = details.localPosition;
  }

  /// Animates between the fitted size and the double-tap zoom level.
  void _onDoubleTap() {
    final service = ref.read(viewerTransformServiceProvider);
    final currentScale = service.scaleOf(_transformationController.value);
    final targetScale = service.doubleTapTargetScale(currentScale);

    final size = context.size;
    if (size == null) return;

    final target = service.zoomMatrix(
      targetScale: targetScale,
      focalPoint: _doubleTapPosition,
      viewportSize: size,
    );

    _zoomAnimation =
        Matrix4Tween(
          begin: _transformationController.value,
          end: target,
        ).animate(
          CurvedAnimation(
            parent: _zoomAnimationController,
            curve: Curves.easeOutCubic,
          ),
        );
    _zoomAnimationController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(viewerTransformServiceProvider);
    final fullBytes = ref.watch(fullImageBytesProvider(widget.item));
    final thumbnail = ref.watch(thumbnailProvider(widget.item));
    final l10n = AppLocalizations.of(context)!;

    final bytes = fullBytes.value ?? thumbnail.value;

    Widget content;
    if (bytes == null || bytes.isEmpty) {
      content = fullBytes.isLoading || thumbnail.isLoading
          ? const Center(child: CircularProgressIndicator())
          : _ViewerMessage(
              icon: Icons.broken_image_outlined,
              message: l10n.labelMediaUnavailable,
            );
    } else {
      content = Image.memory(
        bytes,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => _ViewerMessage(
          icon: Icons.broken_image_outlined,
          message: l10n.labelMediaUnavailable,
        ),
      );
    }

    final mediaQuery = MediaQuery.of(context);
    final baseSettings = mediaQuery.gestureSettings;
    final gestureSettings = _isZoomed
        ? baseSettings
        : const DeviceGestureSettings(touchSlop: _fittedTouchSlop);

    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: _onDoubleTapDown,
      onDoubleTap: _onDoubleTap,
      child: MediaQuery(
        data: mediaQuery.copyWith(gestureSettings: gestureSettings),
        child: _buildZoomable(service, content),
      ),
    );
  }

  Widget _buildZoomable(ViewerTransformService service, Widget content) {
    return InteractiveViewer(
      transformationController: _transformationController,
      minScale: ViewerTransformService.minScale,
      maxScale: ViewerTransformService.maxScale,
      clipBehavior: Clip.none,
      onInteractionStart: (details) {
        if (details.pointerCount > 1) {
          widget.onInteractionStart?.call();
        }
      },
      onInteractionEnd: (details) {
        widget.onInteractionEnd?.call();
      },
      child: Center(
        child: RotatedBox(
          quarterTurns: service.quarterTurns(widget.rotationDegrees),
          child: content,
        ),
      ),
    );
  }
}

/// Centred icon and message used when a page cannot be drawn.
class _ViewerMessage extends StatelessWidget {
  final IconData icon;
  final String message;

  const _ViewerMessage({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Colors.white70),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }
}
