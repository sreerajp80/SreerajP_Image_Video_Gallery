import 'package:in_sreerajp_imgvidgal/models/media_item.dart';

/// Whether [item] can be handed to another app through the share sheet.
///
/// Only an item with a MediaStore address (`content://media/...`) qualifies.
/// That is the only kind the Kotlin side accepts as well, so the app can
/// never hand out one of its own private files (vault, cache) this way.
///
/// Items in the trash or the vault are left out: another app may not be able
/// to read a trashed file, and a vault item is private by choice.
bool canShareItem(MediaItem item) {
  if (item.isTrash || item.isVaulted) return false;

  final uri = Uri.tryParse(item.uri ?? '');
  return uri != null && uri.scheme == 'content' && uri.host == 'media';
}

/// The items in [items] that [canShareItem] allows, in the order given.
List<MediaItem> shareableItems(List<MediaItem> items) =>
    items.where(canShareItem).toList(growable: false);

/// The MIME type to put on a share of [items].
///
/// One item keeps its own type, so the receiving app knows exactly what it
/// gets. Several items share the widest type that still fits them all:
/// `image/*` for only pictures, `video/*` for only videos, `*/*` for a mix.
/// A narrow type matters: some apps list themselves only for `image/*`.
String shareMimeTypeFor(List<MediaItem> items) {
  if (items.isEmpty) return '*/*';

  if (items.length == 1) {
    final own = items.first.mimeType.trim();
    if (_looksLikeMimeType(own)) return own;
    return items.first.isVideo ? 'video/*' : 'image/*';
  }

  final allVideos = items.every((item) => _topLevel(item) == 'video');
  if (allVideos) return 'video/*';
  final allImages = items.every((item) => _topLevel(item) == 'image');
  if (allImages) return 'image/*';
  return '*/*';
}

/// `image` or `video` for [item], from its MIME type or else its media type.
String _topLevel(MediaItem item) {
  final own = item.mimeType.trim().toLowerCase();
  if (_looksLikeMimeType(own)) return own.split('/').first;
  return item.isVideo ? 'video' : 'image';
}

bool _looksLikeMimeType(String value) {
  final parts = value.split('/');
  return parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty;
}
