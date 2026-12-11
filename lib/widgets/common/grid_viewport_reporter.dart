import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/timeline/grid_column_rules.dart';
import 'package:in_sreerajp_imgvidgal/providers/timeline_providers.dart';

/// Tells the grid providers how wide the screen is, as the window turns.
///
/// The timeline lays its rows out in a provider, away from any screen, so
/// the screen shape has to be handed to it. This widget does only that: it
/// reads the size from [MediaQuery] and stores the width factor after the
/// frame (a provider may not change while widgets are being built).
class GridViewportReporter extends ConsumerStatefulWidget {
  final Widget child;

  const GridViewportReporter({super.key, required this.child});

  @override
  ConsumerState<GridViewportReporter> createState() =>
      _GridViewportReporterState();
}

class _GridViewportReporterState extends ConsumerState<GridViewportReporter> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final factor = GridColumnRules.widthFactor(size.width, size.height);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(gridWidthFactorProvider.notifier);
      if ((notifier.state - factor).abs() > 0.01) notifier.state = factor;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Depend on the size so a turn of the phone calls the method above.
    MediaQuery.sizeOf(context);
    return widget.child;
  }
}
