import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/share/share_rules.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';

MediaItem item({
  String id = '42',
  MediaType type = MediaType.image,
  String mimeType = 'image/jpeg',
  String? uri = 'content://media/external/images/media/42',
  bool isTrash = false,
  bool isVaulted = false,
}) {
  return MediaItem(
    id: id,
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

MediaItem video({String id = '7', String mimeType = 'video/mp4'}) => item(
  id: id,
  type: MediaType.video,
  mimeType: mimeType,
  uri: 'content://media/external/video/media/$id',
);

void main() {
  group('canShareItem', () {
    test(
      'any kind of gallery item with a MediaStore address can be shared',
      () {
        expect(canShareItem(item()), isTrue);
        expect(canShareItem(video()), isTrue);
        expect(canShareItem(item(type: MediaType.gif)), isTrue);
        expect(canShareItem(item(type: MediaType.rawImage)), isTrue);
        expect(canShareItem(item(type: MediaType.svg)), isTrue);
      },
    );

    test('trashed or vaulted items cannot', () {
      expect(canShareItem(item(isTrash: true)), isFalse);
      expect(canShareItem(item(isVaulted: true)), isFalse);
    });

    test('only a MediaStore address is accepted', () {
      for (final uri in <String?>[
        null,
        '',
        'file:///storage/emulated/0/DCIM/a.jpg',
        'content://in.sreerajp.imgvidgal.fileprovider/shared_media/a.jpg',
        'content://com.android.externalstorage.documents/document/1',
        'https://example.com/a.jpg',
      ]) {
        expect(canShareItem(item(uri: uri)), isFalse, reason: uri);
      }
    });
  });

  test('shareableItems keeps only shareable items, in order', () {
    final a = item(id: 'a');
    final b = item(id: 'b', isTrash: true);
    final c = video(id: 'c');

    expect(shareableItems(<MediaItem>[a, b, c]), <MediaItem>[a, c]);
  });

  group('shareMimeTypeFor', () {
    test('one item keeps its own type', () {
      expect(shareMimeTypeFor(<MediaItem>[item()]), 'image/jpeg');
      expect(shareMimeTypeFor(<MediaItem>[video()]), 'video/mp4');
    });

    test('one item with a broken type falls back by media type', () {
      expect(shareMimeTypeFor(<MediaItem>[item(mimeType: '')]), 'image/*');
      expect(shareMimeTypeFor(<MediaItem>[video(mimeType: 'mp4')]), 'video/*');
    });

    test('several pictures share as image/*', () {
      expect(
        shareMimeTypeFor(<MediaItem>[
          item(id: 'a'),
          item(id: 'b', type: MediaType.gif, mimeType: 'image/gif'),
        ]),
        'image/*',
      );
    });

    test('several videos share as video/*', () {
      expect(
        shareMimeTypeFor(<MediaItem>[
          video(id: 'a'),
          video(id: 'b', mimeType: 'video/webm'),
        ]),
        'video/*',
      );
    });

    test('a mix of pictures and videos shares as */*', () {
      expect(shareMimeTypeFor(<MediaItem>[item(), video()]), '*/*');
    });

    test('an empty list is */*', () {
      expect(shareMimeTypeFor(const <MediaItem>[]), '*/*');
    });
  });
}
