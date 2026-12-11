import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/pick/pick_rules.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';

MediaItem _item({
  String uri = 'content://media/external/images/media/12',
  MediaType type = MediaType.image,
  String mimeType = 'image/jpeg',
  bool isTrash = false,
  bool isVaulted = false,
}) {
  return MediaItem(
    id: '12',
    path: '/storage/emulated/0/DCIM/a.jpg',
    uri: uri,
    displayName: 'a.jpg',
    mediaType: type,
    mimeType: mimeType,
    size: 10,
    dateAdded: DateTime(2026),
    dateModified: DateTime(2026),
    isTrash: isTrash,
    isVaulted: isVaulted,
  );
}

MediaItem _video() => _item(
  uri: 'content://media/external/video/media/7',
  type: MediaType.video,
  mimeType: 'video/mp4',
);

void main() {
  group('PickRequest', () {
    test('reads the map Kotlin sends', () {
      final request = PickRequest.fromMap(const <String, Object?>{
        'kind': 'video',
        'allowMultiple': true,
      });
      expect(
        request,
        const PickRequest(kind: PickKind.video, allowMultiple: true),
      );
    });

    test('an unknown kind means any, and multiple is off unless true', () {
      final request = PickRequest.fromMap(const <String, Object?>{
        'kind': 'document',
        'allowMultiple': 'yes',
      });
      expect(request.kind, PickKind.any);
      expect(request.allowMultiple, isFalse);
    });
  });

  group('mediaTypesForPick', () {
    test('photos include every picture type, videos only video', () {
      expect(mediaTypesForPick(PickKind.image), contains(MediaType.gif));
      expect(
        mediaTypesForPick(PickKind.image),
        isNot(contains(MediaType.video)),
      );
      expect(mediaTypesForPick(PickKind.video), <MediaType>{MediaType.video});
    });

    test('any shows every type', () {
      expect(mediaTypesForPick(PickKind.any), isEmpty);
    });
  });

  group('canPickItem', () {
    test('a photo row may be picked for a photo or any request', () {
      expect(canPickItem(_item(), PickKind.image), isTrue);
      expect(canPickItem(_item(), PickKind.any), isTrue);
    });

    test('the wrong kind is refused', () {
      expect(canPickItem(_item(), PickKind.video), isFalse);
      expect(canPickItem(_video(), PickKind.image), isFalse);
      expect(canPickItem(_video(), PickKind.video), isTrue);
    });

    test('trash and vault items are never returned', () {
      expect(canPickItem(_item(isTrash: true), PickKind.any), isFalse);
      expect(canPickItem(_item(isVaulted: true), PickKind.any), isFalse);
    });

    test('only a single photo or video MediaStore row qualifies', () {
      for (final uri in <String>[
        'content://media/external/file/12',
        'content://media/external/images/media',
        'content://media/picker/0/com.android.providers.media/media/12',
        'content://media/external/images/media/0',
        'content://media/external/images/media/12abc',
        'content://in.sreerajp.imgvidgal.fileprovider/shared_media/a.jpg',
        'file:///storage/emulated/0/DCIM/a.jpg',
        '',
      ]) {
        expect(
          canPickItem(_item(uri: uri), PickKind.any),
          isFalse,
          reason: uri,
        );
      }
    });
  });

  group('pickMimeTypeFor', () {
    test('keeps the item type, or uses a wide one when it is unknown', () {
      expect(pickMimeTypeFor(_item()), 'image/jpeg');
      expect(pickMimeTypeFor(_item(mimeType: '')), 'image/*');
      expect(
        pickMimeTypeFor(_item(type: MediaType.video, mimeType: 'unknown')),
        'video/*',
      );
    });
  });
}
