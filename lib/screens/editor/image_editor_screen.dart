import 'package:material_ui/material_ui.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/markup_layer.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/rendered_pixels.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/watermark_config.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/providers/editor_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/timeline_providers.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/editor/crop_transform_service.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/editor/editor_preview_rules.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/save_outcome.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/crop_overlay.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/editor_preview_view.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/editor_tool_bar.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/filter_preset_strip.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/markup_canvas.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/redaction_panel.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/selective_mask_overlay.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/selective_mask_panel.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/tone_slider_panel.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/watermark_panel.dart';
import 'package:in_sreerajp_imgvidgal/widgets/media/media_thumbnail.dart';
import 'package:path/path.dart' as p;

/// The non-destructive image editor, opened from the viewer.
///
/// The screen owns no editing logic at all. Every gesture becomes a call on
/// the edit session notifier, and everything on screen is drawn from the
/// session and the preview provider. Nothing is written to disk until the
/// user taps save, and even then a new file is created beside the original.
class ImageEditorScreen extends ConsumerStatefulWidget {
  /// Id of the photo being edited.
  final String mediaId;

  const ImageEditorScreen({super.key, required this.mediaId});

  @override
  ConsumerState<ImageEditorScreen> createState() => _ImageEditorScreenState();
}

class _ImageEditorScreenState extends ConsumerState<ImageEditorScreen> {
  /// The last preview that rendered, kept so the image does not blink white
  /// while the next one is being drawn.
  RenderedPixels? _lastPreview;

  /// Whether [_lastPreview] was drawn without the crop (Crop tool open).
  bool _lastPreviewUncropped = false;

  /// The edit handed to the last save, marked as saved once it succeeds.
  EditSession? _savingSession;

  /// Longest side of the working copy, picked once from the screen so a
  /// rotation does not throw away the decoded photo.
  int? _previewSide;

  /// The working-copy size for this screen: about what the photo area can
  /// show, never more than the old fixed size and never blurry-small.
  int _previewSideFor(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final pixels =
        (screen.shortestSide * MediaQuery.devicePixelRatioOf(context)).round();
    return pixels.clamp(
      AppConstants.editorPreviewSmallestSide,
      AppConstants.editorPreviewMaxSide,
    );
  }

  /// The selective mask currently being tweaked, or null when none is selected.
  String? _selectedMaskId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final items = ref.watch(timelineItemsProvider);

    return items.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => _MessageScaffold(message: l10n.errorScanFailed),
      data: (list) {
        final index = list.indexWhere((item) => item.id == widget.mediaId);
        if (index < 0) {
          return _MessageScaffold(message: l10n.labelMediaUnavailable);
        }

        final item = list[index];
        // A trashed photo is on its way out; editing it would make a copy
        // of something the user chose to throw away.
        if (item.isTrash) {
          return _MessageScaffold(message: l10n.bodyEditorOpenTrashed);
        }
        if (!item.isImage) {
          return _MessageScaffold(message: l10n.bodyEditorCannotOpen);
        }
        if (!ref.read(editorSaveServiceProvider).isEditableSize(item.size)) {
          return _MessageScaffold(message: l10n.bodyEditorTooLarge);
        }

        return _buildEditor(context, item);
      },
    );
  }

  Widget _buildEditor(BuildContext context, MediaItem item) {
    final l10n = AppLocalizations.of(context)!;
    final session = ref.watch(editSessionProvider(item.id));
    // Started as soon as the editor opens and kept while it is open, so the
    // filter strip is ready by the time the user gets to it.
    ref.watch(filterThumbnailsProvider(item));
    final notifier = ref.read(editSessionProvider(item.id).notifier);
    final tool = ref.watch(editorActiveToolProvider);
    final saveState = ref.watch(editorSaveControllerProvider);
    final savedSession = ref.watch(editorSavedSessionProvider(item.id));
    final hasUnsaved = editorHasUnsavedChanges(session, savedSession);

    _listenForSaveResult(item);

    final screen = MediaQuery.sizeOf(context);
    final isLandscape = screen.width > screen.height;
    final savingLine = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Flexible(child: Text(l10n.bodyEditorSaving)),
        ],
      ),
    );
    final toolBar = EditorToolBar(
      activeTool: tool,
      onToolSelected: (next) =>
          ref.read(editorActiveToolProvider.notifier).state = next,
    );

    return PopScope(
      canPop: !hasUnsaved,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard(context)) {
          if (!context.mounted) return;
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          // A shorter bar in landscape gives the photo and panel more room.
          toolbarHeight: isLandscape ? 48 : null,
          title: Text(l10n.titleEditor),
          actions: [
            IconButton(
              onPressed: notifier.canUndo ? notifier.undo : null,
              icon: const Icon(Icons.undo),
              tooltip: l10n.tooltipEditorUndo,
            ),
            IconButton(
              onPressed: notifier.canRedo ? notifier.redo : null,
              icon: const Icon(Icons.redo),
              tooltip: l10n.tooltipEditorRedo,
            ),
            IconButton(
              onPressed: session.isDirty ? notifier.resetAll : null,
              icon: const Icon(Icons.restart_alt),
              tooltip: l10n.tooltipEditorResetAll,
            ),
            TextButton(
              // Off once this exact edit is saved; any new change turns
              // it back on (and a second copy can then be saved).
              onPressed: hasUnsaved && !saveState.isLoading
                  ? () => _save(item, session)
                  : null,
              child: Text(l10n.labelEditorSave),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: isLandscape
              // Landscape: a phone is only about 360 dp tall, so stacking
              // photo, panel and tool bar leaves each too small to use.
              // The photo takes the left side; the controls the right.
              ? Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _buildPreview(context, item, session, tool),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      flex: 2,
                      child: Column(
                        children: [
                          if (saveState.isLoading) savingLine,
                          Expanded(
                            child: _buildToolPanel(
                              context,
                              item,
                              session,
                              tool,
                            ),
                          ),
                          toolBar,
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _buildPreview(context, item, session, tool),
                    ),
                    if (saveState.isLoading) savingLine,
                    Expanded(
                      flex: 2,
                      child: _buildToolPanel(context, item, session, tool),
                    ),
                    toolBar,
                  ],
                ),
        ),
      ),
    );
  }

  /// The photo with the current edit drawn on it, plus the tool's overlay.
  Widget _buildPreview(
    BuildContext context,
    MediaItem item,
    EditSession session,
    EditorTool tool,
  ) {
    final key = EditorImageKey(
      item: item,
      previewSide: _previewSide ??= _previewSideFor(context),
    );
    // Watched here so the worker lives exactly as long as the editor. Its
    // size is the upright working photo's, used for the overlay's shape.
    final worker = ref.watch(editorRenderWorkerProvider(key)).value;

    // While cropping, the preview shows the whole photo with the box on it.
    final uncropped = tool == EditorTool.crop;
    final previewSession = EditorPreviewRules.previewSessionFor(
      session,
      cropToolOpen: uncropped,
    );
    final previewDirty = previewSession.isDirty;

    final preview = ref.watch(
      editorPreviewProvider(
        PreviewRequest(image: key, session: previewSession),
      ),
    );
    // Making the small working copy takes a few seconds on a slow phone.
    // Until it is ready, the full original is shown as it is; Flutter
    // decodes that with the phone's own fast decoder.
    final fullOriginal = ref.watch(editorSourceBytesProvider(item)).value;
    final original =
        ref.watch(editorPreviewSourceProvider(key)).value ?? fullOriginal;

    final pixels = preview.value;
    if (pixels != null) {
      _lastPreview = pixels;
      _lastPreviewUncropped = uncropped;
    }
    // A kept picture from the other mode (cropped vs whole) has the wrong
    // shape, so it is not shown while the new one is drawn.
    final fallback = _lastPreviewUncropped == uncropped ? _lastPreview : null;
    final shown = previewDirty ? (pixels ?? fallback) : null;

    // Busy from the tap until the sharp picture is in, so the user sees that
    // the edit is being applied instead of thinking the tap did nothing.
    final isBusy =
        previewDirty &&
        !preview.hasError &&
        (preview.isLoading || (pixels?.isDraft ?? false));

    return EditorPreviewView(
      previewPixels: shown,
      originalBytes: original,
      hasError: preview.hasError,
      isBusy: isBusy,
      zoomEnabled: _zoomableTools.contains(tool),
      canCompare: previewDirty,
      overlay: _buildOverlay(item, session, tool),
      photoAspectRatio: EditorPreviewRules.aspectRatio(
        shownWidth: shown?.width,
        shownHeight: shown?.height,
        photoWidth: worker?.width,
        photoHeight: worker?.height,
      ),
    );
  }

  /// Tools that only read the photo, so a pinch can zoom it. The others use
  /// finger drags to draw or move the crop box on the unzoomed photo.
  static const Set<EditorTool> _zoomableTools = {
    EditorTool.tune,
    EditorTool.filters,
    EditorTool.watermark,
  };

  /// The gesture layer the active tool needs, if it needs one.
  Widget? _buildOverlay(MediaItem item, EditSession session, EditorTool tool) {
    final notifier = ref.read(editSessionProvider(item.id).notifier);

    switch (tool) {
      case EditorTool.crop:
        return CropOverlay(
          rect: session.crop.rect,
          onChanged: notifier.setCropRect,
          onChangeEnd: notifier.setCropRect,
        );
      case EditorTool.markup:
        return MarkupCanvas(
          layers: session.markup,
          settings: ref.watch(markupToolSettingsProvider),
          onLayerCompleted: notifier.addMarkup,
        );
      case EditorTool.redact:
        return RedactionCanvas(
          regions: session.redactions,
          settings: ref.watch(redactionToolSettingsProvider),
          onRegionCompleted: notifier.addRedaction,
        );
      case EditorTool.masks:
        return SelectiveMaskOverlay(
          masks: session.selectiveMasks,
          selectedMaskId: _selectedMaskId,
          onMaskUpdated: notifier.updateMask,
        );
      case EditorTool.tune:
      case EditorTool.filters:
      case EditorTool.watermark:
        // These tools are driven entirely by the panel below the photo.
        return null;
    }
  }

  /// The controls for the active tool.
  Widget _buildToolPanel(
    BuildContext context,
    MediaItem item,
    EditSession session,
    EditorTool tool,
  ) {
    final notifier = ref.read(editSessionProvider(item.id).notifier);
    // The upright size: a phone photo is often stored sideways with a
    // "turn me" flag, and the crop shape must match what the user sees.
    final imageSize = PixelSize(
      item.uprightWidth ?? 1,
      item.uprightHeight ?? 1,
    );

    switch (tool) {
      case EditorTool.crop:
        return CropControlsPanel(
          transform: session.crop,
          onAspectSelected: (preset) =>
              notifier.setAspectPreset(preset, imageSize),
          onRotateLeft: () =>
              notifier.rotateQuarter(clockwise: false, imageSize: imageSize),
          onRotateRight: () => notifier.rotateQuarter(imageSize: imageSize),
          onFlipHorizontal: notifier.toggleFlipHorizontal,
          onFlipVertical: notifier.toggleFlipVertical,
          onStraightenChanged: notifier.setStraighten,
          onStraightenEnd: notifier.setStraighten,
          onPerspectiveChanged: notifier.setPerspective,
          onPerspectiveEnd: notifier.setPerspective,
          onReset: notifier.resetCrop,
        );

      case EditorTool.tune:
        return ToneSliderPanel(
          adjustments: session.tone,
          onChanged: notifier.setTone,
          onChangeEnd: notifier.setTone,
          onReset: notifier.resetTone,
        );

      case EditorTool.masks:
        return SelectiveMaskPanel(
          masks: session.selectiveMasks,
          selectedMaskId: _selectedMaskId,
          onMaskAdded: (mask) {
            notifier.addMask(mask);
            setState(() => _selectedMaskId = mask.id);
          },
          onMaskUpdated: notifier.updateMask,
          onMaskRemoved: (id) {
            notifier.removeMask(id);
            if (_selectedMaskId == id) {
              setState(() => _selectedMaskId = null);
            }
          },
          onMaskSelected: (id) => setState(() => _selectedMaskId = id),
        );

      case EditorTool.filters:
        return FilterPresetStrip(
          selected: session.filter,
          thumbnails: ref.watch(filterThumbnailsProvider(item)).value,
          onChanged: notifier.setFilter,
          onChangeEnd: notifier.setFilter,
        );

      case EditorTool.markup:
        return MarkupControlsPanel(
          settings: ref.watch(markupToolSettingsProvider),
          onSettingsChanged: (next) =>
              ref.read(markupToolSettingsProvider.notifier).state = next,
          onAddText: () => _addText(item),
          onRemoveLast: notifier.removeLastMarkup,
          canRemove: session.markup.isNotEmpty,
        );

      case EditorTool.redact:
        return RedactionControlsPanel(
          settings: ref.watch(redactionToolSettingsProvider),
          regionCount: session.redactions.length,
          onSettingsChanged: (next) =>
              ref.read(redactionToolSettingsProvider.notifier).state = next,
          onRemoveLast: () {
            if (session.redactions.isEmpty) return;
            notifier.removeRedaction(session.redactions.last.id);
          },
        );

      case EditorTool.watermark:
        return WatermarkPanel(
          config: session.watermark,
          onChanged: notifier.setWatermark,
          onChangeEnd: notifier.setWatermark,
          onPickLogo: () => _pickLogo(item),
        );
    }
  }

  /// Asks for a line of text and drops it in the middle of the photo.
  Future<void> _addText(MediaItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController();

    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.titleMarkupText),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.helpMarkupTextHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionEditorKeepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(l10n.actionMarkupTextAdd),
          ),
        ],
      ),
    );

    controller.dispose();
    if (text == null || text.trim().isEmpty) return;
    if (!mounted) return;

    final settings = ref.read(markupToolSettingsProvider);
    ref
        .read(editSessionProvider(item.id).notifier)
        .addMarkup(
          TextAnnotation(
            id: 'text_${DateTime.now().microsecondsSinceEpoch}',
            colorArgb: settings.colorArgb,
            text: text.trim(),
            // Dropped a little above centre, where it is easy to see and to
            // drag somewhere else later.
            position: const NormalizedPoint(0.15, 0.4),
          ),
        );
  }

  /// Picks the watermark logo from the photos already indexed on the device.
  ///
  /// The app has no file browser of its own and adds no picker package, so
  /// the gallery itself is the picker. Only images are offered.
  Future<void> _pickLogo(MediaItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final items = ref.read(timelineItemsProvider).value ?? const [];
    final images = items.where((candidate) => candidate.isImage).toList();

    final picked = await showDialog<MediaItem>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.actionWatermarkPickLogo),
        content: SizedBox(
          width: double.maxFinite,
          height: 320,
          child: images.isEmpty
              ? Center(child: Text(l10n.bodyNoMediaFound))
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemCount: images.length,
                  itemBuilder: (context, index) {
                    final candidate = images[index];
                    return InkWell(
                      onTap: () => Navigator.of(dialogContext).pop(candidate),
                      child: MediaThumbnail(item: candidate, size: 96),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionEditorKeepEditing),
          ),
        ],
      ),
    );

    if (picked == null || !mounted) return;
    final notifier = ref.read(editSessionProvider(item.id).notifier);
    notifier.setWatermark(
      ref
          .read(editSessionProvider(item.id))
          .watermark
          .copyWith(mode: WatermarkMode.logo, logoPath: picked.path),
    );
  }

  /// Renders at full size and writes the copy.
  Future<void> _save(MediaItem item, EditSession session) async {
    _savingSession = session;
    final bytes = await ref.read(editorSourceBytesProvider(item).future);
    if (!mounted) return;

    if (bytes == null) {
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.bodyEditorCannotOpen)));
      return;
    }

    await ref
        .read(editorSaveControllerProvider.notifier)
        .save(item: item, session: session, sourceBytes: bytes);
  }

  /// Tells the user where the copy went, or that it failed.
  void _listenForSaveResult(MediaItem item) {
    ref.listen<AsyncValue<SaveOutcome?>>(editorSaveControllerProvider, (
      previous,
      next,
    ) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final messenger = ScaffoldMessenger.of(context);

      next.when(
        loading: () {},
        error: (_, _) {
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.errorEditorSaveFailed)),
          );
          ref.read(editorSaveControllerProvider.notifier).clear();
        },
        data: (outcome) {
          if (outcome == null) return;
          // This edit is now in a saved copy, so leaving needs no warning.
          final saved = _savingSession;
          if (saved != null) {
            ref.read(editorSavedSessionProvider(item.id).notifier).state =
                saved;
          }
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                '${l10n.bodyEditorSaved(p.basename(outcome.path))}\n'
                '${l10n.bodyEditorOriginalKept}',
              ),
            ),
          );
          ref.read(editorSaveControllerProvider.notifier).clear();
        },
      );
    });
  }

  /// Asks before leaving with unsaved edits.
  Future<bool> _confirmDiscard(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.titleEditorDiscard),
        content: Text(l10n.bodyEditorDiscardMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionEditorKeepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.actionEditorDiscard),
          ),
        ],
      ),
    );

    return result ?? false;
  }
}

/// A plain screen showing one message, used when the photo cannot be edited.
class _MessageScaffold extends StatelessWidget {
  final String message;

  const _MessageScaffold({required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
