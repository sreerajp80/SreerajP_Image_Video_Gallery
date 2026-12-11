import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/timeline/grid_column_rules.dart';

void main() {
  group('widthFactor', () {
    test('is 1 when the phone is upright', () {
      expect(GridColumnRules.widthFactor(400, 880), 1.0);
    });

    test('is the long side over the short side when sideways', () {
      expect(GridColumnRules.widthFactor(880, 400), closeTo(2.2, 0.001));
    });

    test('is 1 for a size that is empty or not finite', () {
      expect(GridColumnRules.widthFactor(0, 400), 1.0);
      expect(GridColumnRules.widthFactor(double.infinity, 400), 1.0);
    });
  });

  group('effective', () {
    test('keeps the chosen count upright', () {
      expect(GridColumnRules.effective(3, 1.0), 3);
    });

    test('shows more columns sideways', () {
      expect(GridColumnRules.effective(3, 2.2), 7);
    });

    test('never goes past the upper limit', () {
      expect(
        GridColumnRules.effective(5, 4.0),
        GridColumnRules.maxEffectiveColumns,
      );
    });

    test('never drops below the chosen count', () {
      expect(GridColumnRules.effective(4, 0.5), 4);
      expect(GridColumnRules.effective(0, 1.0), 1);
    });
  });
}
