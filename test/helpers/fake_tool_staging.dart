import 'dart:io';

import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/image_codec_channel.dart';

/// Stands in for the native `stageImageAsPng`: writes a small file into a
/// `tool_input` folder under [root], the way Android would, and records the
/// links it was asked for.
class FakeStagingChannel implements ImageCodecChannel {
  final Directory root;
  final List<String> stagedUris = <String>[];
  final List<String> madePaths = <String>[];
  final List<int> maxSides = <int>[];

  /// When set, every stage fails the way an undecodable picture does.
  bool fail = false;

  FakeStagingChannel(this.root);

  @override
  Future<String> stageAsPng({required String uri, required int maxSide}) async {
    stagedUris.add(uri);
    maxSides.add(maxSide);
    if (fail) {
      throw const ImageCodecException('The working copy could not be made');
    }
    final folder = Directory(
      '${root.path}/${AppConstants.toolStagingFolderName}',
    );
    await folder.create(recursive: true);
    final file = File('${folder.path}/copy_${madePaths.length}.png');
    await file.writeAsBytes(<int>[1, 2, 3]);
    madePaths.add(file.path);
    return file.path;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A gallery photo with a MediaStore link and an unreadable path, the way an
/// Android 10 device reports it.
MediaItem stagingTestPhoto({
  String id = '1',
  String? uri = 'content://media/external/images/media/1',
  MediaType type = MediaType.image,
  bool isVaulted = false,
}) {
  final when = DateTime(2026, 3, 15);
  return MediaItem(
    id: id,
    path: '/storage/emulated/0/Pictures/not_readable_by_path.jpg',
    uri: uri,
    displayName: 'photo.jpg',
    mediaType: type,
    mimeType: type == MediaType.video ? 'video/mp4' : 'image/jpeg',
    size: 1000,
    dateAdded: when,
    dateModified: when,
    isVaulted: isVaulted,
  );
}
