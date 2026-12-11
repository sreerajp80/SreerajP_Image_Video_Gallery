import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/ocr/ocr_language.dart';
import 'package:in_sreerajp_imgvidgal/models/ocr/ocr_result.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/services/ocr/ocr_engine.dart';
import 'package:in_sreerajp_imgvidgal/services/ocr/ocr_service.dart';
import 'package:in_sreerajp_imgvidgal/services/ocr/ocr_text_cleaner.dart';
import 'package:flutter_riverpod/legacy.dart';

/// The on-device text reader.
final ocrEngineProvider = Provider<OcrEngine>((ref) {
  return const TesseractOcrEngine();
});

/// Tidies what the reader gives back.
final ocrTextCleanerProvider = Provider<OcrTextCleaner>((ref) {
  return const OcrTextCleaner();
});

/// Reads text out of a picture.
final ocrServiceProvider = Provider<OcrService>((ref) {
  return OcrService(
    engine: ref.watch(ocrEngineProvider),
    cleaner: ref.watch(ocrTextCleanerProvider),
  );
});

/// Which language the text screen is set to.
///
/// English by default. Both languages at once is slower and a little more
/// likely to misread a letter, so it is a choice rather than the starting
/// point.
final ocrLanguageProvider = StateProvider<OcrLanguage>((ref) {
  return OcrLanguage.english;
});

/// Reads one picture and holds the result.
class OcrController extends StateNotifier<AsyncValue<OcrResult?>> {
  final Ref _ref;

  OcrController(this._ref) : super(const AsyncValue.data(null));

  /// Reads the picture [item] in the language currently chosen.
  ///
  /// Tesseract on a large photo takes several seconds, which is why this is
  /// started by a tap rather than by a widget building.
  ///
  /// Tesseract gets a working copy, never the picture's own path. Android 10
  /// refuses to open another app's photo by path, and Tesseract crashes the
  /// whole app on a file it cannot read. The copy is a PNG Android has
  /// already decoded, and it is deleted as soon as the reading is done.
  Future<void> read(MediaItem? item) async {
    state = const AsyncValue.loading();
    final language = _ref.read(ocrLanguageProvider);

    // Neither the stager nor the service throws: every failure comes back as
    // a result with a reason on it, so the screen always has something to
    // say.
    final result = await _ref
        .read(toolImageStagerProvider)
        .useCopy<OcrResult>(
          item,
          run: (path) =>
              _ref.read(ocrServiceProvider).readImage(path, language: language),
          onUnavailable: () =>
              OcrResult.failed(OcrFailure.unreadableImage, language: language),
        );
    if (!mounted) return;
    state = AsyncValue.data(result);
  }

  /// Clears the result, so leaving and returning starts clean.
  void reset() => state = const AsyncValue.data(null);
}

final ocrControllerProvider =
    StateNotifierProvider.autoDispose<OcrController, AsyncValue<OcrResult?>>((
      ref,
    ) {
      return OcrController(ref);
    });
