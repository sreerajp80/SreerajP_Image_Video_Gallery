import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/l10n/sanskrit_fallback_delegates.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/widgets/viewer/video_volume_controls.dart';

Future<void> pumpControls(
  WidgetTester tester, {
  required bool isMuted,
  double volume = 0.5,
  bool enabled = true,
  VoidCallback? onToggleMute,
  ValueChanged<double>? onVolumeChanged,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: VideoVolumeControls(
            isMuted: isMuted,
            volume: volume,
            enabled: enabled,
            onToggleMute: onToggleMute ?? () {},
            onVolumeChanged: onVolumeChanged ?? (_) {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the mute button and calls back when tapped', (
    tester,
  ) async {
    var taps = 0;
    await pumpControls(tester, isMuted: false, onToggleMute: () => taps++);

    expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
    expect(find.byTooltip('Mute'), findsOneWidget);

    await tester.tap(find.byType(IconButton));
    expect(taps, 1);
  });

  testWidgets('a muted clip shows the unmute button', (tester) async {
    await pumpControls(tester, isMuted: true);

    expect(find.byIcon(Icons.volume_off_outlined), findsOneWidget);
    expect(find.byTooltip('Unmute'), findsOneWidget);
  });

  testWidgets('dragging the slider reports a new phone volume', (tester) async {
    double? reported;
    await pumpControls(
      tester,
      isMuted: false,
      volume: 0.2,
      onVolumeChanged: (value) => reported = value,
    );

    await tester.drag(find.byType(Slider), const Offset(60, 0));
    expect(reported, isNotNull);
    expect(reported, greaterThan(0.2));
  });

  testWidgets('disabled controls do not call back', (tester) async {
    var taps = 0;
    await pumpControls(
      tester,
      isMuted: false,
      enabled: false,
      onToggleMute: () => taps++,
    );

    await tester.tap(find.byType(IconButton));
    expect(taps, 0);
  });

  testWidgets('renders in Malayalam and Sanskrit', (tester) async {
    for (final code in <String>['ml', 'sa']) {
      await pumpControls(tester, isMuted: true, locale: Locale(code));
      expect(tester.takeException(), isNull);
      expect(find.byType(VideoVolumeControls), findsOneWidget);
    }
  });
}
