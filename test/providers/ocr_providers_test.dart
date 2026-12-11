import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/models/ocr/ocr_language.dart';
import 'package:in_sreerajp_imgvidgal/models/ocr/ocr_result.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/ocr_providers.dart';
import 'package:in_sreerajp_imgvidgal/services/media/tool_image_stager.dart';
import 'package:in_sreerajp_imgvidgal/services/ocr/ocr_engine.dart';
import 'package:in_sreerajp_imgvidgal/services/ocr/ocr_service.dart';

import '../helpers/fake_tool_staging.dart';

/// Returns fixed text and records what it was asked to read.
class _FakeEngine implements OcrEngine {
  final List<OcrLanguage> languages = <OcrLanguage>[];
  final List<String> paths = <String>[];

  /// Whether the file existed at the moment the engine read it.
  final List<bool> fileExisted = <bool>[];

  /// When set, the engine fails the way a broken native reader does.
  bool fail = false;

  @override
  Future<String> readText(String imagePath, OcrLanguage language) async {
    paths.add(imagePath);
    languages.add(language);
    fileExisted.add(File(imagePath).existsSync());
    if (fail) throw StateError('engine failed');
    return 'Hello world';
  }
}

void main() {
  late _FakeEngine engine;
  late ProviderContainer container;
  late Directory directory;
  late FakeStagingChannel staging;

  setUp(() async {
    engine = _FakeEngine();
    directory = await Directory.systemTemp.createTemp('ocr_providers_test');
    staging = FakeStagingChannel(directory);
    container = ProviderContainer(
      overrides: <Override>[
        ocrEngineProvider.overrideWithValue(engine),
        toolImageStagerProvider.overrideWithValue(
          ToolImageStager(channel: staging),
        ),
      ],
    );
    // Keeps the auto-dispose controller alive for the whole test.
    container.listen(ocrControllerProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('the service is built over the engine and the cleaner', () {
    expect(container.read(ocrServiceProvider), isA<OcrService>());
  });

  test('English is the starting language', () {
    expect(container.read(ocrLanguageProvider), OcrLanguage.english);
  });

  test('starts with no result', () {
    expect(container.read(ocrControllerProvider).value, isNull);
  });

  test('reads with the language the user picked', () async {
    container.read(ocrLanguageProvider.notifier).state = OcrLanguage.malayalam;

    await container
        .read(ocrControllerProvider.notifier)
        .read(stagingTestPhoto());

    expect(engine.languages, <OcrLanguage>[OcrLanguage.malayalam]);
    final result = container.read(ocrControllerProvider).value;
    expect(result, isNotNull);
    expect(result!.failure, isNull);
    expect(result.text, contains('Hello'));
  });

  test('the engine reads a working copy, which is then deleted', () async {
    await container
        .read(ocrControllerProvider.notifier)
        .read(stagingTestPhoto());

    expect(staging.stagedUris, <String>[
      'content://media/external/images/media/1',
    ]);
    // The picture's own path is never handed to Tesseract.
    expect(engine.paths, staging.madePaths);
    expect(engine.fileExisted, <bool>[true]);
    expect(await File(staging.madePaths.single).exists(), isFalse);
  });

  test(
    'a picture that cannot be copied fails without reaching the engine',
    () async {
      staging.fail = true;

      await container
          .read(ocrControllerProvider.notifier)
          .read(stagingTestPhoto());

      final state = container.read(ocrControllerProvider);
      expect(state.hasError, isFalse);
      expect(state.value!.failure, OcrFailure.unreadableImage);
      expect(engine.paths, isEmpty);
    },
  );

  test('a missing item comes back as a failed result, not an error', () async {
    await container.read(ocrControllerProvider.notifier).read(null);

    final state = container.read(ocrControllerProvider);
    expect(state.hasError, isFalse);
    expect(state.value!.failure, OcrFailure.unreadableImage);
    expect(engine.paths, isEmpty);
  });

  test('the copy is deleted even when the engine fails', () async {
    engine.fail = true;

    await container
        .read(ocrControllerProvider.notifier)
        .read(stagingTestPhoto());

    expect(
      container.read(ocrControllerProvider).value!.failure,
      OcrFailure.engineFailed,
    );
    expect(await File(staging.madePaths.single).exists(), isFalse);
  });

  test('reset clears the result', () async {
    await container.read(ocrControllerProvider.notifier).read(null);
    container.read(ocrControllerProvider.notifier).reset();

    expect(container.read(ocrControllerProvider).value, isNull);
  });
}
