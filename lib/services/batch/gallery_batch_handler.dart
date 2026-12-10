import 'dart:typed_data';

import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/batch/batch_action.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/repositories/album_repository.dart';
import 'package:in_sreerajp_imgvidgal/repositories/media_repository.dart';
import 'package:in_sreerajp_imgvidgal/repositories/tag_repository.dart';
import 'package:in_sreerajp_imgvidgal/services/batch/batch_runner_service.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/format_conversion_service.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/output_naming_service.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/pdf_export_service.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/image_render_pipeline.dart';
import 'package:in_sreerajp_imgvidgal/services/vault/vault_import_service.dart';
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';
import 'package:in_sreerajp_imgvidgal/models/batch/batch_options.dart';

// Moved to models so the UI can use it without importing a service (G46).
export 'package:in_sreerajp_imgvidgal/models/batch/batch_options.dart';

/// Does the actual work behind each batch action.
///
/// Every method here is a thin call into a service built in an earlier phase.
/// Nothing new is implemented: converting a photo is Phase 7's job, stamping
/// one is Phase 6's, and encrypting one is Phase 10's. Putting a second copy
/// of any of that here would mean the batch and the single-file screen could
/// start behaving differently, which is the bug this class exists to avoid.
class GalleryBatchHandler extends BatchItemHandler {
  final MediaRepository _mediaRepository;
  final TagRepository _tagRepository;
  final AlbumRepository _albumRepository;
  final VaultImportService _vaultImport;
  final FormatConversionService _conversion;
  final PdfExportService _pdfExport;
  final ImageRenderPipeline _pipeline;
  final OutputNamingService _naming;

  /// What the user chose before the batch started.
  final BatchOptions options;

  GalleryBatchHandler({
    required MediaRepository mediaRepository,
    required TagRepository tagRepository,
    required AlbumRepository albumRepository,
    required VaultImportService vaultImport,
    required FormatConversionService conversion,
    required PdfExportService pdfExport,
    this.options = const BatchOptions(),
    ImageRenderPipeline pipeline = const ImageRenderPipeline(),
    OutputNamingService naming = const OutputNamingService(),
  }) : _mediaRepository = mediaRepository,
       _tagRepository = tagRepository,
       _albumRepository = albumRepository,
       _vaultImport = vaultImport,
       _conversion = conversion,
       _pdfExport = pdfExport,
       _pipeline = pipeline,
       _naming = naming;

  /// The PDF export is the one action that makes a single thing out of many.
  @override
  bool isWholeBatch(BatchAction action) => action == BatchAction.exportPdf;

  @override
  Future<List<String>> begin(BatchAction action, List<MediaItem> items) async {
    if (action != BatchAction.exportPdf) return const <String>[];

    final result = await _pdfExport.export(
      items: items.where((item) => item.isImage).toList(growable: false),
      options: options.pdf,
    );
    return <String>[result.path];
  }

  /// Shreds every original the vault took, in one call.
  ///
  /// [succeeded] holds only items whose encrypted copy and vault row are
  /// saved, so no original is destroyed before it is safe in the vault.
  @override
  Future<void> finish(BatchAction action, List<MediaItem> succeeded) async {
    if (action != BatchAction.moveToVault || !options.shredOriginals) return;
    if (succeeded.isEmpty) return;
    await _vaultImport.shredOriginals(succeeded);
  }

  @override
  Future<String?> handle(BatchAction action, MediaItem item) async {
    switch (action) {
      case BatchAction.convert:
        return _convert(item);

      case BatchAction.watermark:
        return _watermark(item);

      case BatchAction.addTags:
        for (final tagId in options.tagIds) {
          await _tagRepository.addTagToMedia(item.id, tagId);
        }
        return null;

      case BatchAction.removeTags:
        for (final tagId in options.tagIds) {
          await _tagRepository.removeTagFromMedia(item.id, tagId);
        }
        return null;

      case BatchAction.addToAlbum:
        final albumId = options.albumId;
        if (albumId == null) return null;
        await _albumRepository.addMedia(albumId, item.id);
        return null;

      case BatchAction.favourite:
        await _mediaRepository.setFavorite(item.id, true);
        return null;

      case BatchAction.unfavourite:
        await _mediaRepository.setFavorite(item.id, false);
        return null;

      case BatchAction.moveToVault:
        // One at a time through the same service the vault screen uses, so
        // the payload-before-row ordering that protects the user's photo is
        // exactly the ordering a batch gets too. The shred waits for
        // finish(): one request for the whole set means Android asks once,
        // not once per photo. So no shredOriginals here (it defaults off).
        final result = await _vaultImport.importItems(<MediaItem>[item]);
        if (result.succeededIds.isEmpty) {
          throw const BatchItemException('The vault would not take the item');
        }
        return null;

      case BatchAction.moveToTrash:
        // Flagged, not erased. The file stays on disk and the action can be
        // undone, which is what hard rule 4 asks for.
        await _mediaRepository.setTrash(item.id, true);
        return null;

      case BatchAction.transfer:
        // The transfer screen owns the socket and the pairing. The batch's
        // part is only to hand it the selection, which the action bar does
        // by navigating; there is nothing to do per file here.
        return null;

      case BatchAction.share:
        // The action bar opens the share sheet itself; nothing per file.
        return null;

      case BatchAction.exportPdf:
        // Handled entirely by begin().
        return null;
    }
  }

  /// Converts one photo to a new file beside the original.
  Future<String?> _convert(MediaItem item) async {
    final bytes = await _mediaRepository.readOriginalBytes(
      item,
      maxBytes: AppConstants.convertMaxSourceBytes,
    );
    if (bytes == null || bytes.isEmpty) {
      throw const BatchItemException('The item could not be read');
    }

    final encoded = await _conversion.convert(
      sourceBytes: bytes,
      request: options.conversion,
    );

    final file = await _naming.saveBytes(
      sourcePath: item.path,
      suffix: AppConstants.convertOutputSuffix,
      extension: options.conversion.format.extension,
      bytes: encoded.bytes,
    );
    return file.path;
  }

  /// Stamps one photo and saves the result as a new file.
  Future<String?> _watermark(MediaItem item) async {
    final bytes = await _mediaRepository.readOriginalBytes(
      item,
      maxBytes: AppConstants.editorMaxSourceBytes,
    );
    if (bytes == null || bytes.isEmpty) {
      throw const BatchItemException('The item could not be read');
    }

    // An edit session carrying nothing but the stamp. The pipeline runs its
    // usual fixed stage order, so a batch watermark lands in exactly the same
    // place as one applied in the editor.
    final session = EditSession(mediaId: item.id, watermark: options.watermark);

    final result = await _pipeline.renderInBackground(
      RenderRequest(
        sourceBytes: bytes,
        sessionJson: session.toJson(),
        captureDate: item.dateTaken,
      ),
    );

    final file = await _naming.saveBytes(
      sourcePath: item.path,
      suffix: AppConstants.editorOutputSuffix,
      extension: 'jpg',
      bytes: Uint8List.fromList(result.bytes),
    );
    return file.path;
  }
}
