import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';

/// The media types the timeline shows for a pick of [kind].
///
/// An empty set means "every type", which is what [PickKind.any] wants.
Set<MediaType> mediaTypesForPick(PickKind kind) => switch (kind) {
  PickKind.image => const <MediaType>{
    MediaType.image,
    MediaType.gif,
    MediaType.rawImage,
    MediaType.svg,
  },
  PickKind.video => const <MediaType>{MediaType.video},
  PickKind.any => const <MediaType>{},
};

/// Whether [item] may be handed to another app that asked for [kind].
///
/// Only an item with a photo or video MediaStore row address qualifies:
/// `content://media/<volume>/<images|video>/media/<id>`. Kotlin checks the
/// same shape again, so a bug here can never hand out a vault, cache or
/// database file. Trash and vault items are never returned.
bool canPickItem(MediaItem item, PickKind kind) {
  if (item.isTrash || item.isVaulted) return false;
  if (kind == PickKind.image && !item.isImage) return false;
  if (kind == PickKind.video && !item.isVideo) return false;

  final uri = Uri.tryParse(item.uri ?? '');
  if (uri == null || uri.scheme != 'content' || uri.host != 'media') {
    return false;
  }
  final segments = uri.pathSegments;
  return segments.length == 4 &&
      (segments[1] == 'images' || segments[1] == 'video') &&
      segments[2] == 'media' &&
      _idPattern.hasMatch(segments[3]);
}

/// The MIME type to report for [item]: its own, or a wide one when unknown.
String pickMimeTypeFor(MediaItem item) {
  final own = item.mimeType.trim();
  final parts = own.split('/');
  if (parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
    return own;
  }
  return item.isVideo ? 'video/*' : 'image/*';
}

final RegExp _idPattern = RegExp(r'^[1-9][0-9]{0,18}$');
