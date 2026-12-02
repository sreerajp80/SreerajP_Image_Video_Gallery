import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/editor_save_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/image_render_pipeline.dart';
import 'package:path/path.dart' as p;

import '../media/fake_media_store_channel.dart';

void main() {
  const service = EditorSaveService();

  group('buildOutputPath', () {
    test('the first copy gets version one beside the original', () {
      final path = service.buildOutputPath(
        sourcePath: p.join('photos', 'IMG_0001.jpg'),
        format: RenderFormat.jpeg,
        exists: (_) => false,
      );

      expect(p.basename(path), 'IMG_0001_edit1.jpg');
      expect(p.dirname(path), 'photos');
    });

    test('the version number climbs past names already taken', () {
      final taken = <String>{
        p.join('photos', 'IMG_0001_edit1.jpg'),
        p.join('photos', 'IMG_0001_edit2.jpg'),
      };

      final path = service.buildOutputPath(
        sourcePath: p.join('photos', 'IMG_0001.jpg'),
        format: RenderFormat.jpeg,
        exists: taken.contains,
      );

      expect(p.basename(path), 'IMG_0001_edit3.jpg');
    });

    test('the extension follows the render format, not the original', () {
      final path = service.buildOutputPath(
        sourcePath: p.join('photos', 'scan.webp'),
        format: RenderFormat.png,
        exists: (_) => false,
      );

      expect(p.basename(path), 'scan_edit1.png');
    });

    test('the new name is never the original name', () {
      const source = 'IMG_0001.jpg';
      final path = service.buildOutputPath(
        sourcePath: source,
        format: RenderFormat.jpeg,
        exists: (_) => false,
      );

      expect(p.equals(path, source), isFalse);
    });

    test('it gives up cleanly when every version is taken', () {
      expect(
        () => service.buildOutputPath(
          sourcePath: 'IMG_0001.jpg',
          format: RenderFormat.jpeg,
          exists: (_) => true,
        ),
        throwsA(isA<EditorSaveException>()),
      );
    });
  });

  group('isEditableSize', () {
    test('an ordinary photo is editable', () {
      expect(service.isEditableSize(4 * 1024 * 1024), isTrue);
    });

    test('an empty file is not editable', () {
      expect(service.isEditableSize(0), isFalse);
    });

    test('a file over the limit is not editable', () {
      expect(
        service.isEditableSize(AppConstants.editorMaxSourceBytes + 1),
        isFalse,
      );
    });
  });

  group('saveCopy', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('editor_save_test');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('the copy is written and the original is left untouched', () async {
      final source = File(p.join(tempDir.path, 'IMG_0001.jpg'));
      final originalBytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
      await source.writeAsBytes(originalBytes);

      final outcome = await service.saveCopy(
        sourcePath: source.path,
        bytes: Uint8List.fromList(<int>[9, 8, 7]),
        format: RenderFormat.jpeg,
      );

      expect(p.basename(outcome.path), 'IMG_0001_edit1.jpg');
      expect(outcome.sizeBytes, 3);
      expect(await File(outcome.path).readAsBytes(), <int>[9, 8, 7]);
      // The whole point of the phase: the original still has its own bytes.
      expect(await source.readAsBytes(), originalBytes);
    });

    test('saving twice makes two copies, not one overwrite', () async {
      final source = File(p.join(tempDir.path, 'IMG_0002.jpg'));
      await source.writeAsBytes(Uint8List.fromList(<int>[1]));

      final first = await service.saveCopy(
        sourcePath: source.path,
        bytes: Uint8List.fromList(<int>[1, 1]),
        format: RenderFormat.jpeg,
      );
      final second = await service.saveCopy(
        sourcePath: source.path,
        bytes: Uint8List.fromList(<int>[2, 2]),
        format: RenderFormat.jpeg,
      );

      expect(first.path, isNot(second.path));
      expect(await File(first.path).exists(), isTrue);
      expect(await File(second.path).exists(), isTrue);
    });

    test('an empty render is refused rather than written', () async {
      final source = File(p.join(tempDir.path, 'IMG_0003.jpg'));
      await source.writeAsBytes(Uint8List.fromList(<int>[1]));

      expect(
        () => service.saveCopy(
          sourcePath: source.path,
          bytes: Uint8List(0),
          format: RenderFormat.jpeg,
        ),
        throwsA(isA<EditorSaveException>()),
      );
    });

    test('no stray staging file is left behind', () async {
      final source = File(p.join(tempDir.path, 'IMG_0004.jpg'));
      await source.writeAsBytes(Uint8List.fromList(<int>[1]));

      await service.saveCopy(
        sourcePath: source.path,
        bytes: Uint8List.fromList(<int>[5, 5, 5]),
        format: RenderFormat.jpeg,
      );

      final leftovers = tempDir
          .listSync()
          .map((entity) => p.basename(entity.path))
          .where((name) => name.contains('.tmp_'));

      expect(leftovers, isEmpty);
    });
  });

  group('saveCopy through MediaStore (Android 10+)', () {
    late Directory staging;
    late FakeMediaStoreChannel channel;
    late EditorSaveService mediaService;
    final bytes = Uint8List.fromList([1, 2, 3, 4]);

    setUp(() async {
      staging = await Directory.systemTemp.createTemp('editor_save_test');
      channel = FakeMediaStoreChannel();
      mediaService = EditorSaveService(
        mediaStore: channel,
        stagingRoot: () => staging,
      );
    });

    tearDown(() async {
      if (await staging.exists()) await staging.delete(recursive: true);
    });

    List<FileSystemEntity> stagedLeftovers() {
      final folder = Directory(p.join(staging.path, 'editor_save'));
      return folder.existsSync() ? folder.listSync() : const [];
    }

    test('a camera photo is copied into its own folder', () async {
      final outcome = await mediaService.saveCopy(
        sourcePath: '/storage/emulated/0/DCIM/Camera/IMG_1.jpg',
        bytes: bytes,
        format: RenderFormat.jpeg,
      );

      expect(channel.publishedTo, ['DCIM/Camera/IMG_1_edit1.jpg']);
      expect(channel.publishedToBytes.single, bytes);
      expect(outcome.path, endsWith('DCIM/Camera/IMG_1_edit1.jpg'));
      expect(outcome.sizeBytes, bytes.length);
    });

    test('a photo in Download goes to the editor folder instead', () async {
      await mediaService.saveCopy(
        sourcePath: '/storage/emulated/0/Download/pic.png',
        bytes: bytes,
        format: RenderFormat.png,
      );

      expect(channel.publishedTo, [
        '${AppConstants.editorFallbackDirectory}/pic_edit1.png',
      ]);
    });

    test('the staged file is removed after a save', () async {
      await mediaService.saveCopy(
        sourcePath: '/storage/emulated/0/DCIM/Camera/IMG_1.jpg',
        bytes: bytes,
        format: RenderFormat.jpeg,
      );

      expect(stagedLeftovers(), isEmpty);
    });

    test('a refused publish becomes EditorSaveException and leaves no '
        'staged file', () async {
      channel.publishToThrows = true;

      await expectLater(
        mediaService.saveCopy(
          sourcePath: '/storage/emulated/0/DCIM/Camera/IMG_1.jpg',
          bytes: bytes,
          format: RenderFormat.jpeg,
        ),
        throwsA(isA<EditorSaveException>()),
      );
      expect(stagedLeftovers(), isEmpty);
    });

    test('Android 9 and older fall back to the plain file write', () async {
      channel.publishToUnsupported = true;
      final source = File(p.join(staging.path, 'IMG_2.jpg'));
      await source.writeAsBytes([9, 9]);

      final outcome = await mediaService.saveCopy(
        sourcePath: source.path,
        bytes: bytes,
        format: RenderFormat.jpeg,
      );

      expect(outcome.path, p.join(staging.path, 'IMG_2_edit1.jpg'));
      expect(await File(outcome.path).readAsBytes(), bytes);
      // The original is untouched.
      expect(await source.readAsBytes(), [9, 9]);
    });
  });

  group('targetFolderFor', () {
    test('keeps a DCIM or Pictures folder', () {
      expect(
        service.targetFolderFor('/storage/emulated/0/Pictures/Trips/a.jpg'),
        'Pictures/Trips',
      );
    });

    test('anything else goes to the editor folder', () {
      expect(
        service.targetFolderFor('/storage/emulated/0/WhatsApp/Media/a.jpg'),
        AppConstants.editorFallbackDirectory,
      );
    });
  });
}
