import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';
import 'package:in_sreerajp_imgvidgal/providers/pick_providers.dart';
import 'package:in_sreerajp_imgvidgal/services/intent/pick_service.dart';

/// Records what would have gone to Android.
class _RecordingPickService extends PickService {
  final List<List<String>> finished = <List<String>>[];
  final List<List<String>> types = <List<String>>[];
  int cancels = 0;
  bool accept = true;

  @override
  Future<bool> finishPick({
    required List<String> uris,
    required List<String> mimeTypes,
  }) async {
    finished.add(uris);
    types.add(mimeTypes);
    return accept;
  }

  @override
  Future<void> cancelPick() async => cancels++;
}

MediaItem _photo(String id, {bool isTrash = false, bool isVaulted = false}) {
  return MediaItem(
    id: id,
    path: '/storage/emulated/0/DCIM/$id.jpg',
    uri: 'content://media/external/images/media/$id',
    displayName: '$id.jpg',
    mediaType: MediaType.image,
    mimeType: 'image/jpeg',
    size: 10,
    dateAdded: DateTime(2026),
    dateModified: DateTime(2026),
    isTrash: isTrash,
    isVaulted: isVaulted,
  );
}

MediaItem _video(String id) => MediaItem(
  id: id,
  path: '/storage/emulated/0/DCIM/$id.mp4',
  uri: 'content://media/external/video/media/$id',
  displayName: '$id.mp4',
  mediaType: MediaType.video,
  mimeType: 'video/mp4',
  size: 10,
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  late _RecordingPickService service;

  PickController controller(
    PickRequest? request, {
    List<MediaItem> library = const <MediaItem>[],
  }) {
    return PickController(
      service: service,
      request: request,
      loadItems: (ids) async =>
          library.where((item) => ids.contains(item.id)).toList(),
    );
  }

  setUp(() => service = _RecordingPickService());

  test('a single pick sends exactly one address with its type', () async {
    final sent = await controller(
      const PickRequest(kind: PickKind.image),
    ).finishWith(<MediaItem>[_photo('1'), _photo('2')]);

    expect(sent, isTrue);
    expect(service.finished.single, <String>[
      'content://media/external/images/media/1',
    ]);
    expect(service.types.single, <String>['image/jpeg']);
  });

  test('a multiple pick sends every ticked item, in order', () async {
    final pick = controller(
      const PickRequest(kind: PickKind.any, allowMultiple: true),
      library: <MediaItem>[_photo('1'), _video('2'), _photo('3')],
    );

    final sent = await pick.finishWithIds(<String>['3', '2', '1']);

    expect(sent, isTrue);
    expect(service.finished.single, <String>[
      'content://media/external/images/media/3',
      'content://media/external/video/media/2',
      'content://media/external/images/media/1',
    ]);
    expect(service.types.single, <String>[
      'image/jpeg',
      'video/mp4',
      'image/jpeg',
    ]);
  });

  test('trash, vault and wrong-kind items are left out', () async {
    final sent =
        await controller(
          const PickRequest(kind: PickKind.image, allowMultiple: true),
        ).finishWith(<MediaItem>[
          _photo('1', isTrash: true),
          _photo('2', isVaulted: true),
          _video('3'),
          _photo('4'),
        ]);

    expect(sent, isTrue);
    expect(service.finished.single, <String>[
      'content://media/external/images/media/4',
    ]);
  });

  test('nothing pickable means nothing is sent', () async {
    final sent = await controller(
      const PickRequest(kind: PickKind.video),
    ).finishWith(<MediaItem>[_photo('1')]);

    expect(sent, isFalse);
    expect(service.finished, isEmpty);
  });

  test('Android refusing is reported as not sent', () async {
    service.accept = false;
    final sent = await controller(
      const PickRequest(kind: PickKind.image),
    ).finishWith(<MediaItem>[_photo('1')]);
    expect(sent, isFalse);
  });

  test('without a pick request nothing is ever sent or cancelled', () async {
    final pick = controller(null);
    expect(await pick.finishWith(<MediaItem>[_photo('1')]), isFalse);
    await pick.cancel();
    expect(service.finished, isEmpty);
    expect(service.cancels, 0);
  });

  test('cancel tells Android', () async {
    await controller(const PickRequest(kind: PickKind.any)).cancel();
    expect(service.cancels, 1);
  });
}
