import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/core/l10n/sanskrit_fallback_delegates.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/providers/video_tools_providers.dart';
import 'package:in_sreerajp_imgvidgal/widgets/video/trim_preview_row.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows a frame for each end of the cut, rounded to a step', (
    tester,
  ) async {
    final asked = <int>[];
    final frame = Uint8List.fromList(
      img.encodePng(img.Image(width: 4, height: 4)),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          framePreviewProvider.overrideWith((ref, request) async {
            asked.add(request.positionMs);
            return frame;
          }),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TrimPreviewRow(
              path: '/storage/emulated/0/DCIM/clip.mp4',
              uri: 'content://media/external/video/media/1',
              startMs: 1234,
              endMs: 9000,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Start'), findsOneWidget);
    expect(find.textContaining('End'), findsOneWidget);
    // 1234 → 1000; the end looks just inside the cut, 8999 → 8500.
    expect(asked.toSet(), <int>{1000, 8500});
  });
}
