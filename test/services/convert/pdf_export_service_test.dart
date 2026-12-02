import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/convert/pdf_export_options.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/pdf_export_service.dart';
import 'package:path/path.dart' as p;

/// A small solid picture, encoded as PNG.
Uint8List samplePng({int width = 60, int height = 40}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(30, 90, 180));
  return img.encodePng(image);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  /// Items the fake reader was asked for, in order.
  late List<String> readIds;

  /// Stands in for MediaRepository.readOriginalBytes: reads the test file,
  /// or null when it is missing, as the real reader does.
  Future<Uint8List?> fakeReader(MediaItem item, {required int maxBytes}) async {
    readIds.add(item.id);
    final file = File(item.path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.length > maxBytes ? null : bytes;
  }

  final service = PdfExportService(readPage: fakeReader);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('pdf_export_test');
    readIds = <String>[];
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  MediaItem itemFor(String path, {int? size}) {
    final file = File(path);
    final stamp = DateTime(2026, 12, 2);
    return MediaItem(
      id: p.basename(path),
      path: path,
      uri: 'content://media/external/images/media/${p.basename(path)}',
      displayName: p.basename(path),
      mediaType: MediaType.image,
      mimeType: 'image/png',
      size: size ?? (file.existsSync() ? file.lengthSync() : 1024),
      dateAdded: stamp,
      dateModified: stamp,
    );
  }

  Future<MediaItem> writePhoto(String name, {Uint8List? bytes}) async {
    final file = File(p.join(directory.path, name));
    await file.writeAsBytes(bytes ?? samplePng());
    return itemFor(file.path);
  }

  group('export', () {
    test('a real PDF is written beside the first photo', () async {
      final first = await writePhoto('IMG_0001.png');
      final second = await writePhoto('IMG_0002.png');

      final result = await service.export(
        items: <MediaItem>[first, second],
        options: const PdfExportOptions(),
      );

      expect(result.pageCount, 2);
      expect(result.skippedCount, 0);
      expect(p.basename(result.path), 'IMG_0001_album1.pdf');
      expect(p.dirname(result.path), directory.path);

      final written = await File(result.path).readAsBytes();
      // Every PDF file starts with these four characters.
      expect(String.fromCharCodes(written.sublist(0, 4)), '%PDF');
      expect(written.length, result.bytes);
    });

    test('every page is read through the reader, in page order', () async {
      final first = await writePhoto('IMG_0010.png');
      final second = await writePhoto('IMG_0011.png');

      await service.export(
        items: <MediaItem>[second, first],
        options: const PdfExportOptions(),
      );

      expect(readIds, <String>['IMG_0011.png', 'IMG_0010.png']);
    });

    test('the original photos are left exactly as they were', () async {
      final item = await writePhoto('IMG_0003.png');
      final before = await File(item.path).readAsBytes();

      await service.export(
        items: <MediaItem>[item],
        options: const PdfExportOptions(),
      );

      expect(await File(item.path).readAsBytes(), before);
    });

    test('a photo that cannot be read is skipped, not fatal', () async {
      final good = await writePhoto('IMG_0004.png');
      final broken = await writePhoto(
        'BROKEN.png',
        bytes: Uint8List.fromList(List<int>.filled(40, 5)),
      );

      final result = await service.export(
        items: <MediaItem>[good, broken],
        options: const PdfExportOptions(),
      );

      expect(result.pageCount, 1);
      expect(result.skippedCount, 1);
    });

    test('a photo the reader cannot open is skipped as well', () async {
      final good = await writePhoto('IMG_0005.png');
      final missing = itemFor(p.join(directory.path, 'NOT_THERE.png'));

      final result = await service.export(
        items: <MediaItem>[good, missing],
        options: const PdfExportOptions(),
      );

      expect(result.pageCount, 1);
      expect(result.skippedCount, 1);
    });

    test('a photo over the size limit is skipped without being read', () async {
      final good = await writePhoto('IMG_0012.png');
      final huge = itemFor(
        (await writePhoto('HUGE.png')).path,
        size: AppConstants.convertMaxSourceBytes + 1,
      );

      final result = await service.export(
        items: <MediaItem>[good, huge],
        options: const PdfExportOptions(),
      );

      expect(result.skippedCount, 1);
      expect(readIds, <String>['IMG_0012.png']);
    });

    test('progress is reported once per chosen photo', () async {
      final items = <MediaItem>[
        await writePhoto('IMG_0006.png'),
        await writePhoto('IMG_0007.png'),
        await writePhoto('IMG_0008.png'),
      ];

      final seen = <int>[];
      await service.export(
        items: items,
        options: const PdfExportOptions(),
        onProgress: (done, total) {
          seen.add(done);
          expect(total, 3);
        },
      );

      expect(seen, <int>[1, 2, 3]);
    });

    test('an empty selection is refused', () async {
      expect(
        () => service.export(
          items: const <MediaItem>[],
          options: const PdfExportOptions(),
        ),
        throwsA(isA<PdfExportException>()),
      );
    });

    test('a selection where nothing can be read has its own error', () async {
      final broken = await writePhoto(
        'ALL_BAD.png',
        bytes: Uint8List.fromList(List<int>.filled(40, 5)),
      );

      expect(
        () => service.export(
          items: <MediaItem>[broken],
          options: const PdfExportOptions(),
        ),
        throwsA(isA<PdfNothingReadableException>()),
      );
    });

    test('a fit-to-photo document is written just as happily', () async {
      final item = await writePhoto('IMG_0009.png');

      final result = await service.export(
        items: <MediaItem>[item],
        options: const PdfExportOptions(pageSize: PdfPageSize.fitImage),
      );

      expect(result.pageCount, 1);
      expect(await File(result.path).exists(), isTrue);
    });
  });
}
