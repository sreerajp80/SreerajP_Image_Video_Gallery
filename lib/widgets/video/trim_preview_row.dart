import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/providers/video_tools_providers.dart';
import 'package:in_sreerajp_imgvidgal/widgets/common/sized_memory_image.dart';
import 'package:in_sreerajp_imgvidgal/widgets/video/trim_range_bar.dart';

/// Two small frames above the trim bar: where the cut starts and ends.
///
/// Without them the user cuts blind. The frames come from the same frame
/// loader the Frame tab uses. Positions are rounded to [stepMs], so dragging
/// a handle asks for a new frame now and then rather than at every pixel,
/// and the last frame stays on screen while the next one loads.
class TrimPreviewRow extends StatelessWidget {
  final String path;
  final String? uri;
  final int startMs;
  final int endMs;

  /// How finely the preview follows a handle, in milliseconds.
  static const int stepMs = 500;

  const TrimPreviewRow({
    super.key,
    required this.path,
    required this.uri,
    required this.startMs,
    required this.endMs,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Row(
      children: <Widget>[
        Expanded(
          child: _TrimFrame(
            label: l10n.labelTrimStart,
            path: path,
            uri: uri,
            positionMs: startMs,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _TrimFrame(
            label: l10n.labelTrimEnd,
            path: path,
            uri: uri,
            // The last frame of a clip often cannot be read, so the end
            // preview looks just inside the cut.
            positionMs: endMs > 0 ? endMs - 1 : 0,
          ),
        ),
      ],
    );
  }
}

class _TrimFrame extends ConsumerStatefulWidget {
  final String label;
  final String path;
  final String? uri;
  final int positionMs;

  const _TrimFrame({
    required this.label,
    required this.path,
    required this.uri,
    required this.positionMs,
  });

  @override
  ConsumerState<_TrimFrame> createState() => _TrimFrameState();
}

class _TrimFrameState extends ConsumerState<_TrimFrame> {
  /// The last frame that loaded, kept while the next one is fetched.
  Uint8List? _lastFrame;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rounded =
        (widget.positionMs ~/ TrimPreviewRow.stepMs) * TrimPreviewRow.stepMs;
    final frame = ref.watch(
      framePreviewProvider(
        FramePreviewRequest(
          path: widget.path,
          uri: widget.uri,
          positionMs: rounded,
        ),
      ),
    );
    final bytes = frame.value;
    if (bytes != null) _lastFrame = bytes;
    final shown = _lastFrame;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ColoredBox(
              color: theme.colorScheme.surfaceContainerHighest,
              child: shown == null
                  ? Center(
                      child: frame.isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.movie_outlined),
                    )
                  : SizedMemoryImage(
                      shown,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${widget.label} · ${formatDuration(widget.positionMs)}',
          style: theme.textTheme.bodySmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
