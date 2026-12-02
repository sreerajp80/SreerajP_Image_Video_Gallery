import 'dart:io';
import 'dart:typed_data';

import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/vault/restore_target_rules.dart';
import 'package:in_sreerajp_imgvidgal/core/storage/atomic_saver.dart';
import 'package:in_sreerajp_imgvidgal/services/media/media_store_channel.dart';
import 'package:in_sreerajp_imgvidgal/services/media/media_store_publisher.dart';
import 'package:path/path.dart' as p;
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';

/// Thrown when an output file cannot be named or written.
final class OutputSaveException extends FeatureException {
  const OutputSaveException(super.message, {super.cause});
}

/// Names and writes every file Phase 7 produces.
///
/// This is where the non-destructive promise is kept for conversions,
/// resizes, PDFs, frames, GIFs, and trims alike. The source path is only
/// ever read. The result goes beside it under a name that is not yet taken.
///
/// On Android 10 and newer (when built with a [MediaStoreChannel]) the file
/// is added through MediaStore, because Android 10 refuses a plain file
/// write into shared folders such as `DCIM/Camera`. A photo whose source
/// folder cannot take photos goes to [AppConstants.outputFallbackDirectory];
/// a PDF always goes to [AppConstants.pdfOutputDirectory]. On Android 9 and
/// older the file is written with [AtomicSaver], so a failure part way
/// through leaves nothing half-written behind.
class OutputNamingService {
  /// Null for callers that only need the naming rule, and for the vault's
  /// Android 9 path; [saveBytes] then uses the plain file write.
  final MediaStoreChannel? _mediaStore;

  /// Where files are staged before MediaStore takes them.
  final Directory Function() _stagingRoot;

  const OutputNamingService({
    MediaStoreChannel? mediaStore,
    Directory Function() stagingRoot = _systemTemp,
  }) : _mediaStore = mediaStore,
       _stagingRoot = stagingRoot;

  static Directory _systemTemp() => Directory.systemTemp;

  /// MIME types MediaStore is asked to take, by file extension.
  static const Map<String, String> _mimeTypes = <String, String>{
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'gif': 'image/gif',
    'bmp': 'image/bmp',
    'pdf': 'application/pdf',
  };

  /// Builds the next unused `<name><suffix><n>.<extension>` beside [sourcePath].
  ///
  /// `IMG_0001.jpg` with suffix `_conv` becomes `IMG_0001_conv1.webp`, then
  /// `_conv2`, and so on. [exists] decides whether a candidate is taken; it
  /// is a parameter so the naming rule can be tested without writing files.
  String buildOutputPath({
    required String sourcePath,
    required String suffix,
    required String extension,
    required bool Function(String path) exists,
  }) {
    if (sourcePath.isEmpty) {
      throw const OutputSaveException('There is no source file to name after');
    }

    final directory = p.dirname(sourcePath);
    final baseName = p.basenameWithoutExtension(sourcePath);
    final cleanExtension = extension.startsWith('.')
        ? extension.substring(1)
        : extension;

    for (
      var version = 1;
      version <= AppConstants.convertMaxVersionAttempts;
      version++
    ) {
      final candidate = p.join(
        directory,
        '$baseName$suffix$version.$cleanExtension',
      );
      if (!exists(candidate)) return candidate;
    }

    // Every version number is taken, which realistically means something is
    // wrong rather than that the user made a thousand copies.
    throw const OutputSaveException(
      'Could not find an unused name for the new file',
    );
  }

  /// Writes [bytes] beside [sourcePath] under a fresh name.
  ///
  /// Returns the file that was written. Any failure leaves the original
  /// exactly as it was.
  Future<File> saveBytes({
    required String sourcePath,
    required String suffix,
    required String extension,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty) {
      throw const OutputSaveException('There is nothing to save');
    }

    final targetPath = reserveOutputPath(
      sourcePath: sourcePath,
      suffix: suffix,
      extension: extension,
    );

    try {
      final mediaStore = _mediaStore;
      final mimeType = mimeTypeFor(extension);
      if (mediaStore != null && mimeType != null) {
        final published =
            await MediaStorePublisher(
              mediaStore,
              stagingRoot: _stagingRoot,
              stagingFolder: 'output_save',
            ).publish(
              bytes: bytes,
              displayName: p.basename(targetPath),
              mimeType: mimeType,
              relativePath: targetFolderFor(sourcePath, mimeType: mimeType),
            );
        if (published != null) return File(published);
      }

      // Android 9 and older: shared folders still take a plain file write.
      return await AtomicSaver.writeBytes(targetPath, bytes);
    } on OutputSaveException {
      rethrow;
    } catch (error) {
      throw OutputSaveException('The file could not be saved', cause: error);
    }
  }

  /// The MIME type for a file [extension] (with or without the dot), or
  /// null when it is not one MediaStore is asked to take.
  static String? mimeTypeFor(String extension) {
    final clean = extension.startsWith('.')
        ? extension.substring(1)
        : extension;
    return _mimeTypes[clean.toLowerCase()];
  }

  /// The MediaStore folder a new file made from [sourcePath] goes into on
  /// Android 10+: the source's own folder for a photo when MediaStore takes
  /// photos there, [AppConstants.outputFallbackDirectory] when not, and
  /// [AppConstants.pdfOutputDirectory] for every PDF.
  String targetFolderFor(String sourcePath, {required String mimeType}) {
    if (mimeType == 'application/pdf') return AppConstants.pdfOutputDirectory;
    return RestoreTargetRules.relativePathFor(
      sourcePath,
      isVideo: false,
      fallback: AppConstants.outputFallbackDirectory,
    );
  }

  /// Picks a free path beside [sourcePath] without writing to it yet.
  ///
  /// Used by the video trim, where Android writes the file itself and only
  /// needs to be told where it should go.
  String reserveOutputPath({
    required String sourcePath,
    required String suffix,
    required String extension,
  }) {
    final targetPath = buildOutputPath(
      sourcePath: sourcePath,
      suffix: suffix,
      extension: extension,
      exists: (path) => File(path).existsSync(),
    );

    // Guard against ever pointing at the source, however the name was built.
    // Overwriting the user's own file is the one thing that must not happen.
    if (p.equals(targetPath, sourcePath)) {
      throw const OutputSaveException(
        'The new file would overwrite the original',
      );
    }

    return targetPath;
  }

  /// Whether a file of [sizeBytes] is small enough for the converter to open.
  ///
  /// Converting decodes the whole picture into memory, so a very large file
  /// is refused with a message rather than risking the app being killed.
  bool isConvertibleSize(int sizeBytes) =>
      sizeBytes > 0 && sizeBytes <= AppConstants.convertMaxSourceBytes;
}
