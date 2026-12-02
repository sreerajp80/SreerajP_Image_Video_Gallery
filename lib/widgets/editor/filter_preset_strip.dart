import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/filter_preset.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/editor_slider_row.dart';

/// The row of one-tap looks, with a strength slider under it.
///
/// Each look is a small picture of the photo with that look on it, so the
/// user can see what a filter does before tapping it.
class FilterPresetStrip extends StatelessWidget {
  final FilterPreset selected;

  /// One picture per [FilterPresetId.values] entry, or null while they are
  /// still being made. Each tile shows a plain swatch until then.
  final List<Uint8List>? thumbnails;
  final ValueChanged<FilterPreset> onChanged;

  /// Called when the strength slider is let go, so undo gets one step.
  final ValueChanged<FilterPreset> onChangeEnd;

  const FilterPresetStrip({
    super.key,
    required this.selected,
    this.thumbnails,
    required this.onChanged,
    required this.onChangeEnd,
  });

  /// The name of [id] in the user's language.
  static String labelFor(AppLocalizations l10n, FilterPresetId id) {
    switch (id) {
      case FilterPresetId.none:
        return l10n.labelFilterNone;
      case FilterPresetId.mono:
        return l10n.labelFilterMono;
      case FilterPresetId.sepia:
        return l10n.labelFilterSepia;
      case FilterPresetId.vintage:
        return l10n.labelFilterVintage;
      case FilterPresetId.vivid:
        return l10n.labelFilterVivid;
      case FilterPresetId.cool:
        return l10n.labelFilterCool;
      case FilterPresetId.warm:
        return l10n.labelFilterWarm;
      case FilterPresetId.fade:
        return l10n.labelFilterFade;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // Scrolls instead of spilling over the tool bar when the panel is
    // short, as it is in landscape.
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: FilterPresetId.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final id = FilterPresetId.values[index];
                final pictures = thumbnails;
                return _FilterTile(
                  label: labelFor(l10n, id),
                  semanticsLabel: l10n.labelA11yFilterPreview(
                    labelFor(l10n, id),
                  ),
                  picture: pictures != null && index < pictures.length
                      ? pictures[index]
                      : null,
                  selected: selected.id == id,
                  // Picking a look starts it at full strength, which is what
                  // the tile's picture is showing.
                  onTap: () => onChangeEnd(FilterPreset(id: id)),
                );
              },
            ),
          ),
          if (selected.id != FilterPresetId.none)
            EditorSliderRow(
              label: l10n.labelFilterIntensity,
              value: selected.intensity,
              min: 0,
              neutral: 1,
              onChanged: (value) =>
                  onChanged(selected.copyWith(intensity: value)),
              onChangeEnd: (value) =>
                  onChangeEnd(selected.copyWith(intensity: value)),
            ),
        ],
      ),
    );
  }
}

/// One look on the strip: its picture, with its name under it.
class _FilterTile extends StatelessWidget {
  final String label;
  final String semanticsLabel;
  final Uint8List? picture;
  final bool selected;
  final VoidCallback onTap;

  const _FilterTile({
    required this.label,
    required this.semanticsLabel,
    required this.picture,
    required this.selected,
    required this.onTap,
  });

  static const double _side = 64;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bytes = picture;

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: _side + 8,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: _side,
                height: _side,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected ? scheme.primary : Colors.transparent,
                    width: 3,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: bytes == null
                      ? ColoredBox(color: scheme.surfaceContainerHighest)
                      : Image.memory(
                          bytes,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (context, _, _) =>
                              ColoredBox(color: scheme.surfaceContainerHighest),
                        ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: selected ? scheme.primary : null,
                  fontWeight: selected ? FontWeight.w600 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
