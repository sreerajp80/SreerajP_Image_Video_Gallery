import 'package:in_sreerajp_imgvidgal/models/media_item.dart';

/// Tells screenshots apart from other pictures.
///
/// The "Looks the same" check compares tiny 8 × 8 fingerprints. Two
/// screenshots of the same app screen (a contact list, a chat) share the
/// same layout and colours, so their fingerprints match even when the text
/// on them is different. The fingerprint cannot read text, so screenshots
/// are left out of that check. Byte-for-byte copies are still found.
class ScreenshotRules {
  const ScreenshotRules._();

  /// Whether [item] looks like a screenshot, by its folder or file name.
  static bool isScreenshot(MediaItem item) {
    final path = item.path.replaceAll(r'\', '/').toLowerCase();
    if (path.contains('/screenshots/')) return true;
    final name = item.displayName.toLowerCase();
    return name.startsWith('screenshot');
  }
}
