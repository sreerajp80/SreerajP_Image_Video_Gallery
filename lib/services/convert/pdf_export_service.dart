import 'package:flutter/foundation.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/convert/pdf_export_failure.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/convert/conversion_request.dart';
import 'package:in_sreerajp_imgvidgal/models/convert/pdf_export_options.dart';
import 'package:in_sreerajp_imgvidgal/models/convert/resize_spec.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/format_conversion_service.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/output_naming_service.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/pdf_layout_service.dart';
import 'package:pdf/pdf.dart';
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';
import 'package:in_sreerajp_imgvidgal/core/logging/app_logger.dart';
import 'package:in_sreerajp_imgvidgal/models/convert/pdf_export_result.dart';

// Moved to models so the UI can use it without importing a service (G46).
export 'package:in_sreerajp_imgvidgal/models/convert/pdf_export_result.dart';
export 'package:in_sreerajp_imgvidgal/models/convert/pdf_export_failure.dart';

/// Thrown when no PDF could be produced at all.
final class PdfExportException extends FeatureException {
  const PdfExportException(super.message, {super.cause});
}

/// Reads a photo's original bytes, or null when it cannot be read or is
/// over [maxBytes].
///
/// In the app this is `MediaRepository.readOriginalBytes`, which reads the
/// item's `content://` uri through MediaStore. A plain read by path is
/// refused for shared folders on Android 10.
typedef PdfPageReader =
    Future<Uint8List?> Function(MediaItem item, {required int maxBytes});

/// Builds a PDF document from a list of photos.
///
/// Each photo is shrunk and re-encoded as a JPEG first, on a background
/// isolate, so a twenty-photo document does not come out at hundreds of
/// megabytes. The JPEG is then embedded as it is, without a second decode.
///
/// A photo that cannot be read is skipped rather than failing the whole
/// export, because one damaged file in a long selection should not cost the
/// user the other nineteen pages.
class PdfExportService {
  final PdfPageReader _readPage;
  final FormatConversionService _conversionService;
  final PdfLayoutService _layoutService;
  final OutputNamingService _namingService;

  PdfExportService({
    required PdfPageReader readPage,
    FormatConversionService? conversionService,
    PdfLayoutService layoutService = const PdfLayoutService(),
    OutputNamingService namingService = const OutputNamingService(),
  }) : _readPage = readPage,
       _conversionService = conversionService ?? FormatConversionService(),
       _layoutService = layoutService,
       _namingService = namingService;

  /// Exports [items], in page order, as one PDF named after the first.
  ///
  /// [onProgress] is called after each photo is prepared, so the screen can
  /// show how far along the export is.
  Future<PdfExportResult> export({
    required List<MediaItem> items,
    required PdfExportOptions options,
    void Function(int done, int total)? onProgress,
  }) async {
    if (items.isEmpty) {
      throw const PdfExportException('No photos were chosen');
    }

    final chosen = items
        .take(_layoutService.pageCount(items.length))
        .toList(growable: false);

    final prepared = <_PreparedPage>[];
    var skipped = 0;

    for (var index = 0; index < chosen.length; index++) {
      final page = await _preparePage(chosen[index], options);
      if (page == null) {
        skipped++;
      } else {
        prepared.add(page);
      }
      onProgress?.call(index + 1, chosen.length);
    }

    if (prepared.isEmpty) {
      throw const PdfNothingReadableException(
        'None of the chosen photos could be read',
      );
    }

    final bytes = await _buildDocument(prepared, options);
    final file = await _namingService.saveBytes(
      // Only names the file (and, on Android 9 and older, picks its folder).
      sourcePath: chosen.first.path,
      suffix: AppConstants.pdfOutputSuffix,
      extension: 'pdf',
      bytes: bytes,
    );

    return PdfExportResult(
      path: file.path,
      bytes: bytes.length,
      pageCount: prepared.length,
      skippedCount: skipped,
    );
  }

  /// Reads one photo and turns it into a page-ready JPEG.
  ///
  /// Returns null when the photo is missing, too big, or unreadable. Every
  /// failure here is expected rather than exceptional, so it is swallowed
  /// and reported as a skip.
  Future<_PreparedPage?> _preparePage(
    MediaItem item,
    PdfExportOptions options,
  ) async {
    try {
      // Checked before reading, so a huge file is never loaded at all.
      if (!_namingService.isConvertibleSize(item.size)) return null;

      final sourceBytes = await _readPage(
        item,
        maxBytes: AppConstants.convertMaxSourceBytes,
      );
      if (sourceBytes == null || sourceBytes.isEmpty) return null;
      final encoded = await _conversionService.convert(
        sourceBytes: sourceBytes,
        request: ConversionRequest(
          quality: options.effectiveQuality,
          resize: const ResizeSpec(
            mode: ResizeMode.longestSide,
            longestSide: AppConstants.pdfImageMaxSide,
          ),
        ),
      );

      return _PreparedPage(
        jpegBytes: encoded.bytes,
        width: encoded.width,
        height: encoded.height,
      );
    } catch (error) {
      AppLogger.warning('Preparing one PDF page failed', error: error);
      // One bad photo must not cost the user the rest of the document.
      return null;
    }
  }

  /// Lays the prepared photos out and writes the document bytes.
  Future<Uint8List> _buildDocument(
    List<_PreparedPage> pages,
    PdfExportOptions options,
  ) async {
    try {
      final document = PdfDocument();

      for (final page in pages) {
        final size = _layoutService.pageSize(
          options: options,
          imageWidth: page.width,
          imageHeight: page.height,
        );
        final placement = _layoutService.placement(
          options: options,
          page: size,
          imageWidth: page.width,
          imageHeight: page.height,
        );

        final image = PdfImage.jpeg(document, image: page.jpegBytes);
        final pdfPage = PdfPage(
          document,
          pageFormat: PdfPageFormat(size.width, size.height),
        );

        // PDF measures upwards from the bottom left, while the layout
        // service works downwards from the top left, so the top edge is
        // flipped here and nowhere else.
        final bottom = size.height - placement.top - placement.height;
        pdfPage.getGraphics().drawImage(
          image,
          placement.left,
          bottom,
          placement.width,
          placement.height,
        );
      }

      return await document.save();
    } catch (error) {
      throw PdfExportException('The PDF could not be created', cause: error);
    }
  }
}

/// One photo, ready to be placed on a page.
@immutable
class _PreparedPage {
  final Uint8List jpegBytes;
  final int width;
  final int height;

  const _PreparedPage({
    required this.jpegBytes,
    required this.width,
    required this.height,
  });
}
