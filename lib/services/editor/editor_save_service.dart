import 'dart:io';
import 'dart:typed_data';

import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/vault/restore_target_rules.dart';
import 'package:in_sreerajp_imgvidgal/core/storage/atomic_saver.dart';
import 'package:in_sreerajp_imgvidgal/services/media/media_store_channel.dart';
import 'package:in_sreerajp_imgvidgal/services/media/media_store_publisher.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/image_render_pipeline.dart';
import 'package:path/path.dart' as p;
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/save_outcome.dart';

// Moved to models so the UI can use it without importing a service (G46).
export 'package:in_sreerajp_imgvidgal/models/editor/save_outcome.dart';

/// Thrown when an edited copy cannot be written.
final class EditorSaveException extends FeatureException {
  const EditorSaveException(super.message, {super.cause});
}

/// Writes the edited photo out as a new file, never over the original.
///
/// This is where the non-destructive promise is actually kept. The original
/// path is only ever read, never opened for writing and never deleted. The
/// copy goes next to it under a versioned name.
///
/// On Android 10 and newer the copy is added through MediaStore, because
/// Android 10 refuses a plain file write into shared folders such as
/// `DCIM/Camera`. The bytes are staged in the app's own temp folder first and
/// that staged file is always removed afterwards. On Android 9 and older,
/// which have no MediaStore folders, the copy is written with [AtomicSaver]
/// so a failure part way through leaves nothing behind.
class EditorSaveService {
  /// Null only for callers that just need [isEditableSize] or the naming
  /// rule; [saveCopy] then uses the plain file write.
  final MediaStoreChannel? _mediaStore;

  /// Where staged copies are written before MediaStore takes them.
  final Directory Function() _stagingRoot;

  const EditorSaveService({
    MediaStoreChannel? mediaStore,
    Directory Function() stagingRoot = _systemTemp,
  }) : _mediaStore = mediaStore,
       _stagingRoot = stagingRoot;

  static Directory _systemTemp() => Directory.systemTemp;

  /// Builds the name of the next unused copy for [sourcePath].
  ///
  /// `IMG_0001.jpg` becomes `IMG_0001_edit1.jpg`, then `_edit2`, and so on.
  /// [exists] decides whether a candidate name is taken; it is a parameter so
  /// the naming rule can be tested without writing files.
  String buildOutputPath({
    required String sourcePath,
    required RenderFormat format,
    required bool Function(String path) exists,
  }) {
    final directory = p.dirname(sourcePath);
    final baseName = p.basenameWithoutExtension(sourcePath);
    final extension = format.extension;

    for (
      var version = 1;
      version <= AppConstants.editorMaxVersionAttempts;
      version++
    ) {
      final candidate = p.join(
        directory,
        '$baseName${AppConstants.editorOutputSuffix}$version.$extension',
      );
      if (!exists(candidate)) return candidate;
    }

    // Every version number is taken, which realistically means something is
    // wrong rather than that the user made a thousand edits.
    throw const EditorSaveException(
      'Could not find an unused name for the edited copy',
    );
  }

  /// Writes [bytes] beside [sourcePath] under a fresh versioned name.
  ///
  /// Returns where the copy landed. Any failure leaves the original photo
  /// exactly as it was.
  Future<SaveOutcome> saveCopy({
    required String sourcePath,
    required Uint8List bytes,
    required RenderFormat format,
  }) async {
    if (bytes.isEmpty) {
      throw const EditorSaveException('There is nothing to save');
    }

    final targetPath = buildOutputPath(
      sourcePath: sourcePath,
      format: format,
      exists: (path) => File(path).existsSync(),
    );

    // Guard against ever pointing at the original, however the name was
    // built. Overwriting the user's photo is the one thing that must not
    // happen here.
    if (p.equals(targetPath, sourcePath)) {
      throw const EditorSaveException(
        'The edited copy would overwrite the original',
      );
    }

    try {
      final mediaStore = _mediaStore;
      if (mediaStore != null) {
        final published = await _publish(
          mediaStore,
          sourcePath: sourcePath,
          fileName: p.basename(targetPath),
          bytes: bytes,
          format: format,
        );
        if (published != null) return published;
      }

      // Android 9 and older: shared folders still take a plain file write.
      final file = await AtomicSaver.writeBytes(targetPath, bytes);
      return SaveOutcome(path: file.path, sizeBytes: bytes.length);
    } on EditorSaveException {
      rethrow;
    } catch (error) {
      throw EditorSaveException(
        'The edited copy could not be saved',
        cause: error,
      );
    }
  }

  /// The MediaStore folder the copy of [sourcePath] goes into, e.g.
  /// `DCIM/Camera`, or [AppConstants.editorFallbackDirectory] when that
  /// folder cannot take photos (e.g. `Download`).
  String targetFolderFor(String sourcePath) {
    return RestoreTargetRules.relativePathFor(
      sourcePath,
      isVideo: false,
      fallback: AppConstants.editorFallbackDirectory,
    );
  }

  /// Stages [bytes] and hands them to MediaStore. Null on Android 9 and older.
  Future<SaveOutcome?> _publish(
    MediaStoreChannel mediaStore, {
    required String sourcePath,
    required String fileName,
    required Uint8List bytes,
    required RenderFormat format,
  }) async {
    final path =
        await MediaStorePublisher(
          mediaStore,
          stagingRoot: _stagingRoot,
          stagingFolder: 'editor_save',
        ).publish(
          bytes: bytes,
          displayName: fileName,
          mimeType: format == RenderFormat.jpeg ? 'image/jpeg' : 'image/png',
          relativePath: targetFolderFor(sourcePath),
        );
    if (path == null) return null;
    return SaveOutcome(path: path, sizeBytes: bytes.length);
  }

  /// Whether a file of [sizeBytes] is small enough for the editor to open.
  ///
  /// Editing decodes the whole photo into memory, so a very large file is
  /// refused with a message rather than risking the app being killed.
  bool isEditableSize(int sizeBytes) =>
      sizeBytes > 0 && sizeBytes <= AppConstants.editorMaxSourceBytes;
}
