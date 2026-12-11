import 'dart:math' as math;

/// Works out how many grid columns to draw on the current screen shape.
///
/// The user picks a density by pinching (1 to 5 columns). That number means
/// "columns when the phone is held upright". Turned sideways, the screen is
/// two or more times wider, so the same number would give huge tiles and less
/// than one row on screen. The grid therefore scales the chosen number by how
/// much wider the screen is than its short side.
class GridColumnRules {
  const GridColumnRules._();

  /// Most columns ever drawn, however wide the screen.
  static const int maxEffectiveColumns = 12;

  /// How much wider the screen is than its short side: 1.0 when upright,
  /// about 2.2 for a 20:9 phone held sideways.
  ///
  /// Returns 1.0 for a size that is empty or not finite, so a test or a
  /// first frame with no size yet keeps the chosen density.
  static double widthFactor(double width, double height) {
    if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
      return 1.0;
    }
    final shortSide = math.min(width, height);
    return width / shortSide;
  }

  /// The column count to draw for the chosen [baseColumns] and [widthFactor].
  static int effective(int baseColumns, double widthFactor) {
    final base = math.max(1, baseColumns);
    final factor = widthFactor.isFinite && widthFactor > 1 ? widthFactor : 1.0;
    final scaled = (base * factor).round();
    return scaled.clamp(base, maxEffectiveColumns);
  }
}
