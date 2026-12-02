import 'package:in_sreerajp_imgvidgal/models/editor/crop_transform.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';

/// Small pure rules for what the editor's preview shows.
///
/// Kept out of the screen so they can be unit tested.
class EditorPreviewRules {
  const EditorPreviewRules._();

  /// The session the preview is drawn from.
  ///
  /// While the Crop tool is open the crop box itself is left out, so the
  /// whole photo stays in view with the box drawn on top of it: the box is
  /// measured in fractions of that whole (turned, levelled) photo. Turns,
  /// flips, straighten and tilt still apply. Every other tool sees the real
  /// session, crop included. Save always uses the real session.
  static EditSession previewSessionFor(
    EditSession session, {
    required bool cropToolOpen,
  }) {
    if (!cropToolOpen || session.crop.rect.isFull) return session;
    return session.copyWith(
      crop: session.crop.copyWith(rect: NormalizedRect.full),
    );
  }

  /// Width / height of the picture on screen, or null while unknown.
  ///
  /// [shownWidth]/[shownHeight] are the rendered preview's size when an edit
  /// is shown (a draft has the same shape); otherwise the working photo's
  /// size ([photoWidth]/[photoHeight], already turned upright) is used.
  static double? aspectRatio({
    int? shownWidth,
    int? shownHeight,
    int? photoWidth,
    int? photoHeight,
  }) {
    double? ratio(int? w, int? h) =>
        (w != null && h != null && w > 0 && h > 0) ? w / h : null;
    return ratio(shownWidth, shownHeight) ?? ratio(photoWidth, photoHeight);
  }
}
