import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/core/l10n/sanskrit_fallback_delegates.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/markup_layer.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/rendered_pixels.dart';
import 'package:in_sreerajp_imgvidgal/providers/editor_providers.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/editor_preview_view.dart';
import 'package:in_sreerajp_imgvidgal/widgets/editor/markup_canvas.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // A plain red 8 x 8 edit, as raw RGBA pixels.
  final edited = RenderedPixels(
    rgba: Uint8List.fromList([
      for (var i = 0; i < 64; i++) ...[200, 0, 0, 255],
    ]),
    width: 8,
    height: 8,
  );
  final original = Uint8List.fromList(
    img.encodePng(img.Image(width: 8, height: 4)),
  );

  Widget host({
    required bool zoomEnabled,
    bool canCompare = true,
    bool isBusy = false,
  }) {
    return ProviderScope(
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 400,
            child: EditorPreviewView(
              previewPixels: edited,
              originalBytes: original,
              hasError: false,
              zoomEnabled: zoomEnabled,
              canCompare: canCompare,
              isBusy: isBusy,
            ),
          ),
        ),
      ),
    );
  }

  double scaleOf(WidgetTester tester) {
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    return viewer.transformationController!.value.getMaxScaleOnAxis();
  }

  Future<void> pinchOut(WidgetTester tester) async {
    final centre = tester.getCenter(find.byType(InteractiveViewer));
    final first = await tester.startGesture(centre - const Offset(20, 0));
    final second = await tester.startGesture(centre + const Offset(20, 0));
    await tester.pump();
    for (var step = 0; step < 5; step++) {
      await first.moveBy(const Offset(-20, 0));
      await second.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a pinch zooms the photo in a reading tool', (tester) async {
    await tester.pumpWidget(host(zoomEnabled: true));

    await pinchOut(tester);

    expect(scaleOf(tester), greaterThan(1.5));
  });

  testWidgets('a pinch does nothing in a drawing tool', (tester) async {
    await tester.pumpWidget(host(zoomEnabled: false));

    await pinchOut(tester);

    expect(scaleOf(tester), closeTo(1, 0.001));
  });

  testWidgets('switching to a drawing tool resets the zoom', (tester) async {
    await tester.pumpWidget(host(zoomEnabled: true));
    await pinchOut(tester);
    expect(scaleOf(tester), greaterThan(1.5));

    await tester.pumpWidget(host(zoomEnabled: false));

    expect(scaleOf(tester), closeTo(1, 0.001));
  });

  testWidgets('holding compare shows the original, letting go the edit', (
    tester,
  ) async {
    await tester.pumpWidget(host(zoomEnabled: true));
    // The raw pixels become a picture asynchronously.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.byType(RawImage), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    final hold = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.compare)),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      same(original),
    );

    await hold.up();
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('before anything changed the original is shown', (tester) async {
    await tester.pumpWidget(host(zoomEnabled: true, canCompare: false));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    // Only the original's Image is drawn; no picture made from the edit.
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('no compare button before anything changed', (tester) async {
    await tester.pumpWidget(host(zoomEnabled: true, canCompare: false));

    expect(find.byIcon(Icons.compare), findsNothing);
  });

  testWidgets('a busy edit shows a spinner with its label over the photo', (
    tester,
  ) async {
    await tester.pumpWidget(host(zoomEnabled: true, isBusy: true));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.bySemanticsLabel('Applying edit'), findsOneWidget);
    // The photo stays under the spinner.
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('no spinner once the edit is drawn', (tester) async {
    await tester.pumpWidget(host(zoomEnabled: true));

    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  group('overlay placement', () {
    const overlayKey = Key('overlay');

    Widget withOverlay({double? ratio, Widget? overlay}) {
      return ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: EditorPreviewView(
                  previewPixels: edited,
                  originalBytes: original,
                  hasError: false,
                  zoomEnabled: false,
                  canCompare: true,
                  photoAspectRatio: ratio,
                  overlay: overlay ?? const SizedBox.expand(key: overlayKey),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('the overlay covers the photo, not the bars around it', (
      tester,
    ) async {
      // A 2:1 photo in a 400 x 400 area sits at 400 x 200, from y = 100.
      await tester.pumpWidget(withOverlay(ratio: 2));

      final box = tester.getRect(find.byKey(overlayKey));
      expect(box.width, 400);
      expect(box.height, 200);
      expect(box.top, 100);
      expect(box.left, 0);
    });

    testWidgets('a tall photo leaves bars at the sides instead', (
      tester,
    ) async {
      await tester.pumpWidget(withOverlay(ratio: 0.5));

      final box = tester.getRect(find.byKey(overlayKey));
      expect(box.size, const Size(200, 400));
      expect(box.left, 100);
    });

    testWidgets('no overlay while the photo shape is unknown', (tester) async {
      await tester.pumpWidget(withOverlay());

      expect(find.byKey(overlayKey), findsNothing);
    });

    testWidgets('a markup drag is measured in fractions of the photo', (
      tester,
    ) async {
      MarkupLayer? drawn;
      await tester.pumpWidget(
        withOverlay(
          ratio: 2,
          overlay: MarkupCanvas(
            layers: const <MarkupLayer>[],
            settings: const MarkupToolSettings(),
            onLayerCompleted: (layer) => drawn = layer,
          ),
        ),
      );

      // From the photo's left edge to its right edge, along its middle
      // (the photo spans x 0..400, y 100..300).
      final gesture = await tester.startGesture(const Offset(1, 200));
      for (final x in <double>[41, 121, 201, 281, 361, 399]) {
        await gesture.moveTo(Offset(x, 200));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();

      final stroke = drawn! as DoodleStroke;
      expect(stroke.points.first.x, closeTo(0, 0.01));
      expect(stroke.points.first.y, closeTo(0.5, 0.01));
      expect(stroke.points.last.x, closeTo(1, 0.01));
    });
  });
}
