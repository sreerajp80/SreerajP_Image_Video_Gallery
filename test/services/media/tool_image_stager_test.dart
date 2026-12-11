import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/services/media/tool_image_stager.dart';

import '../../helpers/fake_tool_staging.dart';

void main() {
  late Directory root;
  late FakeStagingChannel channel;
  late ToolImageStager stager;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tool_image_stager_test');
    channel = FakeStagingChannel(root);
    stager = ToolImageStager(channel: channel);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  group('stage', () {
    test('copies through the MediaStore link, never the path', () async {
      final path = await stager.stage(stagingTestPhoto());

      expect(path, isNotNull);
      expect(await File(path!).exists(), isTrue);
      expect(channel.stagedUris, <String>[
        'content://media/external/images/media/1',
      ]);
      expect(channel.maxSides, <int>[AppConstants.toolStagingMaxSide]);
    });

    test('a picture Android cannot decode gives null, not an error', () async {
      channel.fail = true;

      expect(await stager.stage(stagingTestPhoto()), isNull);
    });

    test('nothing is copied for a missing item or a missing link', () async {
      expect(await stager.stage(null), isNull);
      expect(await stager.stage(stagingTestPhoto(uri: null)), isNull);
      expect(await stager.stage(stagingTestPhoto(uri: '  ')), isNull);
      expect(channel.stagedUris, isEmpty);
    });

    test('a vault item is never copied to disk', () async {
      expect(await stager.stage(stagingTestPhoto(isVaulted: true)), isNull);
      expect(channel.stagedUris, isEmpty);
    });

    test('a video is not copied', () async {
      expect(
        await stager.stage(stagingTestPhoto(type: MediaType.video)),
        isNull,
      );
      expect(channel.stagedUris, isEmpty);
    });
  });

  group('release', () {
    test('deletes the working copy', () async {
      final path = await stager.stage(stagingTestPhoto());

      await stager.release(path);

      expect(await File(path!).exists(), isFalse);
    });

    test('never deletes a file outside the working folder', () async {
      final photo = File('${root.path}/real_photo.png');
      await photo.writeAsBytes(<int>[9]);

      await stager.release(photo.path);

      expect(await photo.exists(), isTrue);
    });

    test('a null or already deleted path is fine', () async {
      await stager.release(null);
      await stager.release(
        '${root.path}/${AppConstants.toolStagingFolderName}/gone.png',
      );
    });
  });

  group('useCopy', () {
    test('runs on the copy and deletes it afterwards', () async {
      String? seen;

      final result = await stager.useCopy<String>(
        stagingTestPhoto(),
        run: (path) async {
          seen = path;
          expect(await File(path).exists(), isTrue);
          return 'done';
        },
        onUnavailable: () => 'unavailable',
      );

      expect(result, 'done');
      expect(seen, isNot(contains('not_readable_by_path')));
      expect(await File(seen!).exists(), isFalse);
    });

    test('deletes the copy even when the tool throws', () async {
      await expectLater(
        stager.useCopy<String>(
          stagingTestPhoto(),
          run: (_) async => throw StateError('tool failed'),
          onUnavailable: () => 'unavailable',
        ),
        throwsStateError,
      );

      expect(await File(channel.madePaths.single).exists(), isFalse);
    });

    test('gives the fallback when no copy can be made', () async {
      channel.fail = true;
      var ran = false;

      final result = await stager.useCopy<String>(
        stagingTestPhoto(),
        run: (_) async {
          ran = true;
          return 'done';
        },
        onUnavailable: () => 'unavailable',
      );

      expect(result, 'unavailable');
      expect(ran, isFalse);
    });
  });

  test('isWorkingCopy only accepts PNGs in the working folder', () {
    const folder = AppConstants.toolStagingFolderName;
    expect(ToolImageStager.isWorkingCopy('/cache/$folder/a.png'), isTrue);
    expect(ToolImageStager.isWorkingCopy('/cache/$folder/a.jpg'), isFalse);
    expect(ToolImageStager.isWorkingCopy('/cache/other/a.png'), isFalse);
    expect(
      ToolImageStager.isWorkingCopy('/cache/$folder/../Pictures/a.png'),
      isFalse,
    );
  });
}
