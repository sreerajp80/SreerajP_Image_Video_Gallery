import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/filter_preset.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/image_render_pipeline.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/editor_render_worker.dart';

void main() {
  Uint8List redPhoto({int width = 40, int height = 20}) {
    final image = img.Image(width: width, height: height);
    img.fill(image, color: img.ColorRgb8(220, 30, 30));
    return img.encodePng(image);
  }

  const session = EditSession(mediaId: 'm');

  test('renders raw RGBA pixels of the kept photo', () async {
    final worker = await EditorRenderWorker.start(redPhoto());
    addTearDown(worker.close);

    expect(worker.width, 40);
    expect(worker.height, 20);

    final pixels = await worker.render(session);

    expect(pixels, isNotNull);
    expect(pixels!.isValid, isTrue);
    expect(pixels.width, 40);
    expect(pixels.rgba.sublist(0, 4), [220, 30, 30, 255]);
  });

  test(
    'applies the filter and keeps the original for the next render',
    () async {
      final worker = await EditorRenderWorker.start(redPhoto());
      addTearDown(worker.close);

      final mono = await worker.render(
        session.copyWith(filter: const FilterPreset(id: FilterPresetId.mono)),
      );
      final plain = await worker.render(session);

      final r = mono!.rgba[0], g = mono.rgba[1], b = mono.rgba[2];
      expect((r - g).abs(), lessThan(3));
      expect((g - b).abs(), lessThan(3));
      // The kept photo was not changed by the mono render.
      expect(plain!.rgba.sublist(0, 3), [220, 30, 30]);
    },
  );

  test('only the newest of several waiting requests is rendered', () async {
    final worker = await EditorRenderWorker.start(
      redPhoto(width: 400, height: 300),
    );
    addTearDown(worker.close);

    final first = worker.render(session);
    final skipped = worker.render(
      session.copyWith(filter: const FilterPreset(id: FilterPresetId.sepia)),
    );
    final newest = worker.render(
      session.copyWith(filter: const FilterPreset(id: FilterPresetId.mono)),
    );

    // The first request's draft was already running; a newer request then
    // waited, so the first one skips its sharp step.
    expect(await first, isNull);
    expect(await skipped, isNull);
    expect(await newest, isNotNull);
  });

  group('draft then sharp', () {
    test(
      'a quick small draft comes first, then the full-size picture',
      () async {
        final worker = await EditorRenderWorker.start(
          redPhoto(width: 300, height: 200),
        );
        addTearDown(worker.close);

        final steps = await worker
            .renderSteps(
              session.copyWith(
                filter: const FilterPreset(id: FilterPresetId.mono),
              ),
            )
            .toList();

        expect(steps, hasLength(2));
        expect(steps[0].isDraft, isTrue);
        expect(steps[0].width, 100);
        // Height follows the shape of the photo, rounded: 200 / 3 ≈ 66.7.
        expect(steps[0].height, closeTo(200 / 3, 1));
        expect(steps[0].isValid, isTrue);
        expect(steps[1].isDraft, isFalse);
        expect(steps[1].width, 300);
        expect(steps[1].height, 200);
      },
    );

    test('a newer request skips the older one\'s sharp step', () async {
      final worker = await EditorRenderWorker.start(
        redPhoto(width: 300, height: 200),
      );
      addTearDown(worker.close);

      final older = worker.renderSteps(session).toList();
      final newer = worker
          .renderSteps(
            session.copyWith(
              filter: const FilterPreset(id: FilterPresetId.mono),
            ),
          )
          .toList();

      final olderSteps = await older;
      final newerSteps = await newer;

      expect(olderSteps.map((s) => s.isDraft), [true]);
      expect(newerSteps.map((s) => s.isDraft), [true, false]);
      // The sharp picture is the newer edit: mono, so grey.
      final last = newerSteps.last.rgba;
      expect((last[0] - last[1]).abs(), lessThan(3));
    });

    test('a photo too small for a draft gets only the sharp picture', () async {
      final worker = await EditorRenderWorker.start(redPhoto());
      addTearDown(worker.close);

      final steps = await worker.renderSteps(session).toList();

      expect(steps.map((s) => s.isDraft), [false]);
    });

    test('draftDivisor 1 turns the draft off', () async {
      final worker = await EditorRenderWorker.start(
        redPhoto(width: 300, height: 200),
        draftDivisor: 1,
      );
      addTearDown(worker.close);

      final steps = await worker.renderSteps(session).toList();

      expect(steps.map((s) => s.isDraft), [false]);
    });

    test('after close, the stream ends with nothing', () async {
      final worker = await EditorRenderWorker.start(
        redPhoto(width: 300, height: 200),
      );
      await worker.close();

      expect(await worker.renderSteps(session).toList(), isEmpty);
    });
  });

  test('a photo that cannot be read fails to start', () async {
    await expectLater(
      EditorRenderWorker.start(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<ImageRenderException>()),
    );
  });

  test('after close, requests resolve to null', () async {
    final worker = await EditorRenderWorker.start(redPhoto());
    await worker.close();

    expect(await worker.render(session), isNull);
  });
}
