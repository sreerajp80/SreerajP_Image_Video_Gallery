import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/editor/editor_preview_rules.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/crop_transform.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';

void main() {
  const cropped = EditSession(
    mediaId: 'm',
    crop: CropTransform(
      rect: NormalizedRect(left: 0.2, top: 0.1, right: 0.8, bottom: 0.9),
      quarterTurns: 1,
    ),
  );

  group('previewSessionFor', () {
    test('with the Crop tool open the box is left out, the turn kept', () {
      final preview = EditorPreviewRules.previewSessionFor(
        cropped,
        cropToolOpen: true,
      );

      expect(preview.crop.rect.isFull, isTrue);
      expect(preview.crop.quarterTurns, 1);
    });

    test('any other tool sees the real crop', () {
      final preview = EditorPreviewRules.previewSessionFor(
        cropped,
        cropToolOpen: false,
      );

      expect(preview, same(cropped));
    });

    test('nothing cropped: the session is passed on as it is', () {
      const plain = EditSession(mediaId: 'm');

      expect(
        EditorPreviewRules.previewSessionFor(plain, cropToolOpen: true),
        same(plain),
      );
    });
  });

  group('aspectRatio', () {
    test('the shown preview wins', () {
      expect(
        EditorPreviewRules.aspectRatio(
          shownWidth: 300,
          shownHeight: 100,
          photoWidth: 600,
          photoHeight: 800,
        ),
        3,
      );
    });

    test('without a shown preview the working photo is used', () {
      expect(
        EditorPreviewRules.aspectRatio(photoWidth: 600, photoHeight: 800),
        0.75,
      );
    });

    test('unknown or empty sizes give null', () {
      expect(EditorPreviewRules.aspectRatio(), isNull);
      expect(
        EditorPreviewRules.aspectRatio(photoWidth: 0, photoHeight: 800),
        isNull,
      );
    });
  });
}
