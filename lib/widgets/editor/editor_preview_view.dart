import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/viewer/viewer_transform_service.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/rendered_pixels.dart';
import 'package:in_sreerajp_imgvidgal/providers/viewer_providers.dart';
import 'package:material_ui/material_ui.dart';

/// The photo area of the editor: the live preview, pinch-to-zoom, and a
/// button to hold for the original.
///
/// It only draws bytes it is given. Rendering happens in the providers.
class EditorPreviewView extends ConsumerStatefulWidget {
  /// The current edit as raw pixels, or null while the first render is
  /// still running. Ignored when nothing is edited ([canCompare] false).
  final RenderedPixels? previewPixels;

  /// The photo before any edit: shown while nothing is edited, while the
  /// first render runs, and while the compare button is held.
  final Uint8List? originalBytes;

  /// Whether the last render failed, so a message replaces the spinner.
  final bool hasError;

  /// Whether a pinch may zoom. Off for tools whose finger drags draw on the
  /// photo, so the two gestures never fight.
  final bool zoomEnabled;

  /// Whether the compare button is offered (only once something changed).
  final bool canCompare;

  /// The active tool's gesture layer, drawn over the photo.
  ///
  /// It is laid exactly over the photo (not the grey bars around it), so
  /// the fractions it measures touches in are fractions of the photo, which
  /// is what the renderer uses.
  final Widget? overlay;

  /// Width / height of the picture on screen. Needed to place [overlay]
  /// over the photo; while it is null the overlay is not shown, so nothing
  /// can be drawn in the wrong place.
  final double? photoAspectRatio;

  /// Whether an edit is still being drawn. A small spinner then sits in a
  /// corner of the photo, over the last picture, so a tap never looks like
  /// it did nothing.
  final bool isBusy;

  const EditorPreviewView({
    super.key,
    required this.previewPixels,
    required this.originalBytes,
    required this.hasError,
    required this.zoomEnabled,
    required this.canCompare,
    this.overlay,
    this.photoAspectRatio,
    this.isBusy = false,
  });

  @override
  ConsumerState<EditorPreviewView> createState() => _EditorPreviewViewState();
}

class _EditorPreviewViewState extends ConsumerState<EditorPreviewView>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformationController =
      TransformationController();

  late final AnimationController _zoomAnimationController;
  Animation<Matrix4>? _zoomAnimation;

  /// Where the last double tap landed, used as the zoom focal point.
  Offset _doubleTapPosition = Offset.zero;

  /// True while the compare button is held down.
  bool _showOriginal = false;

  /// The latest edit, turned into a picture the GPU can draw.
  ui.Image? _image;

  /// Which pixels [_image] was made from, so they are not converted twice.
  RenderedPixels? _imageSource;

  @override
  void initState() {
    super.initState();
    _zoomAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_applyZoomAnimation);
    _convert(widget.previewPixels);
  }

  /// Turns [pixels] into a [ui.Image] off the build, then swaps it in.
  ///
  /// The old picture stays on screen until the new one is ready, so nothing
  /// blinks. A conversion that finishes after a newer one started is thrown
  /// away.
  void _convert(RenderedPixels? pixels) {
    if (pixels == null || identical(pixels, _imageSource) || !pixels.isValid) {
      return;
    }
    _imageSource = pixels;
    ui.decodeImageFromPixels(
      pixels.rgba,
      pixels.width,
      pixels.height,
      ui.PixelFormat.rgba8888,
      (image) {
        if (!mounted || !identical(_imageSource, pixels)) {
          image.dispose();
          return;
        }
        final old = _image;
        setState(() => _image = image);
        old?.dispose();
      },
    );
  }

  @override
  void didUpdateWidget(EditorPreviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A drawing tool works on the unzoomed photo, so leaving zoom on would
    // put the finger somewhere other than where the line lands.
    if (oldWidget.zoomEnabled && !widget.zoomEnabled) {
      _zoomAnimationController.stop();
      _transformationController.value = Matrix4.identity();
    }
    if (!widget.canCompare && _showOriginal) {
      _showOriginal = false;
    }
    _convert(widget.previewPixels);
  }

  @override
  void dispose() {
    _zoomAnimationController.removeListener(_applyZoomAnimation);
    _zoomAnimationController.dispose();
    _transformationController.dispose();
    _image?.dispose();
    super.dispose();
  }

  void _applyZoomAnimation() {
    final animation = _zoomAnimation;
    if (animation == null) return;
    _transformationController.value = animation.value;
  }

  /// Animates between the fitted size and the double-tap zoom level.
  void _onDoubleTap() {
    final service = ref.read(viewerTransformServiceProvider);
    final currentScale = service.scaleOf(_transformationController.value);
    final size = context.size;
    if (size == null) return;

    final target = service.zoomMatrix(
      targetScale: service.doubleTapTargetScale(currentScale),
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

  static bool _isUsableRatio(double? ratio) =>
      ratio != null && ratio.isFinite && ratio > 0;

  void _setShowOriginal(bool value) {
    if (_showOriginal == value) return;
    setState(() => _showOriginal = value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final original = widget.originalBytes;
    final showOriginal = _showOriginal && widget.canCompare && original != null;
    // No pixels given means "nothing current to show" (e.g. just switched
    // between the whole and the cropped photo): the kept picture would have
    // the wrong shape, so the photo itself is shown until the new one lands.
    final edited = widget.canCompare && widget.previewPixels != null
        ? _image
        : null;
    final hasPicture = edited != null || original != null;

    final Widget image;
    if (!showOriginal && edited != null) {
      image = RawImage(image: edited, fit: BoxFit.contain);
    } else if (original != null) {
      image = Image.memory(
        original,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        // A photo the decoder chokes on shows a message instead of taking
        // the editor down with it.
        errorBuilder: (context, _, _) =>
            Center(child: Text(l10n.bodyEditorCannotOpen)),
      );
    } else {
      image = Center(
        child: widget.hasError
            ? Text(l10n.errorEditorPreviewFailed)
            : const CircularProgressIndicator(),
      );
    }

    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: GestureDetector(
              onDoubleTapDown: widget.zoomEnabled
                  ? (details) => _doubleTapPosition = details.localPosition
                  : null,
              onDoubleTap: widget.zoomEnabled ? _onDoubleTap : null,
              child: InteractiveViewer(
                transformationController: _transformationController,
                minScale: ViewerTransformService.minScale,
                maxScale: ViewerTransformService.maxScale,
                panEnabled: widget.zoomEnabled,
                scaleEnabled: widget.zoomEnabled,
                child: SizedBox.expand(child: image),
              ),
            ),
          ),
          if (hasPicture &&
              !showOriginal &&
              widget.overlay != null &&
              _isUsableRatio(widget.photoAspectRatio))
            // The same box BoxFit.contain gives the photo: as large as fits,
            // centred, in the photo's shape.
            Center(
              child: AspectRatio(
                aspectRatio: widget.photoAspectRatio!,
                child: widget.overlay,
              ),
            ),
          if (widget.isBusy && hasPicture)
            Positioned(
              right: 12,
              top: 12,
              child: _BusyBadge(label: l10n.labelEditorApplying),
            ),
          if (widget.canCompare && original != null)
            Positioned(
              right: 12,
              bottom: 12,
              child: _HoldToCompareButton(
                tooltip: l10n.tooltipEditorHoldOriginal,
                pressed: showOriginal,
                onChanged: _setShowOriginal,
              ),
            ),
        ],
      ),
    );
  }
}

/// A small spinner on a dark round backing, so it shows on light and dark
/// photos alike. Read out as [label] by a screen reader.
class _BusyBadge extends StatelessWidget {
  final String label;

  const _BusyBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      liveRegion: true,
      excludeSemantics: true,
      child: Container(
        width: 36,
        height: 36,
        padding: const EdgeInsets.all(8),
        decoration: const BoxDecoration(
          color: Color(0x99000000),
          shape: BoxShape.circle,
        ),
        child: const CircularProgressIndicator(
          strokeWidth: 2.5,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// A round button that reports true while held and false when let go.
///
/// A plain [IconButton] only fires on release, which cannot drive a
/// "show while held" compare. A screen reader user taps it to switch
/// between the edit and the original instead.
class _HoldToCompareButton extends StatelessWidget {
  final String tooltip;
  final bool pressed;
  final ValueChanged<bool> onChanged;

  const _HoldToCompareButton({
    required this.tooltip,
    required this.pressed,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      toggled: pressed,
      label: tooltip,
      onTap: () => onChanged(!pressed),
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: Listener(
          onPointerDown: (_) => onChanged(true),
          onPointerUp: (_) => onChanged(false),
          onPointerCancel: (_) => onChanged(false),
          child: Material(
            color: pressed ? scheme.primary : scheme.surfaceContainerHigh,
            shape: const CircleBorder(),
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Icon(
                Icons.compare,
                color: pressed ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
