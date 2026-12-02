import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/filter_preset.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/filter_preset_strip.dart';
import 'package:material_ui/material_ui.dart';

import 'package:in_sreerajp_imgvidgal/core/l10n/sanskrit_fallback_delegates.dart';

void main() {
  Widget host({
    required FilterPreset selected,
    List<Uint8List>? thumbnails,
    ValueChanged<FilterPreset>? onChangeEnd,
  }) {
    return MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: FilterPresetStrip(
          selected: selected,
          thumbnails: thumbnails,
          onChanged: (_) {},
          onChangeEnd: onChangeEnd ?? (_) {},
        ),
      ),
    );
  }

  testWidgets('shows a name for each look before pictures arrive', (
    tester,
  ) async {
    await tester.pumpWidget(host(selected: FilterPreset.none));

    expect(find.text('Original'), findsOneWidget);
    expect(find.text('Mono'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('draws the pictures once they are ready', (tester) async {
    final picture = img.encodePng(img.Image(width: 4, height: 4));
    final pictures = [for (final _ in FilterPresetId.values) picture];

    await tester.pumpWidget(
      host(selected: FilterPreset.none, thumbnails: pictures),
    );

    expect(find.byType(Image), findsWidgets);
  });

  testWidgets('tapping a look picks it at full strength', (tester) async {
    FilterPreset? picked;
    await tester.pumpWidget(
      host(
        selected: FilterPreset.none,
        onChangeEnd: (preset) => picked = preset,
      ),
    );

    await tester.tap(find.text('Mono'));

    expect(picked, const FilterPreset(id: FilterPresetId.mono));
  });

  testWidgets('the strength slider shows only for a real look', (tester) async {
    await tester.pumpWidget(host(selected: FilterPreset.none));
    expect(find.byType(Slider), findsNothing);

    await tester.pumpWidget(
      host(selected: const FilterPreset(id: FilterPresetId.vivid)),
    );
    expect(find.byType(Slider), findsOneWidget);
  });
}
