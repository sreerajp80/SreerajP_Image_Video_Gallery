import 'dart:io';

import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/logging/app_logger.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/services/convert/image_codec_channel.dart';
import 'package:path/path.dart' as p;

/// Makes short-lived working copies of gallery pictures for tools that need a
/// real file: the code scanner and the text reader.
///
/// Why not the picture's own path: on Android 10 scoped storage refuses to
/// open another app's photo by path, and Tesseract crashes the whole app (on
/// a native thread no Dart `catch` can reach) when it gets a file it cannot
/// read. Android opens the picture through MediaStore and writes an upright
/// PNG into the app's private cache instead, so every tool gets a file it can
/// read, and a picture Android cannot decode never reaches a tool at all.
///
/// Each copy is deleted as soon as its tool is done. Copies left behind by an
/// app kill are swept on the native side the next time one is made.
///
/// Vault items are never copied: they decrypt to memory only, and a plaintext
/// copy on disk would work against the vault.
class ToolImageStager {
  final ImageCodecChannel _channel;
  final int _maxSide;

  ToolImageStager({
    required ImageCodecChannel channel,
    int maxSide = AppConstants.toolStagingMaxSide,
  }) : _channel = channel,
       _maxSide = maxSide;

  /// Makes a working copy of [item] and returns its path, or null when there
  /// is nothing that can be copied.
  ///
  /// Never throws. The caller must [release] the path when done; [useCopy]
  /// does both.
  Future<String?> stage(MediaItem? item) async {
    if (item == null || item.isVaulted || !item.isImage) return null;
    final uri = item.uri;
    if (uri == null || uri.trim().isEmpty) return null;

    try {
      return await _channel.stageAsPng(uri: uri, maxSide: _maxSide);
    } catch (error) {
      // No name, path or link in the log: they can say what the photo is.
      AppLogger.warning('A working copy could not be made', error: error);
      return null;
    }
  }

  /// Deletes a working copy made by [stage].
  ///
  /// Only a PNG inside the working folder is ever deleted, so a wrong path
  /// can never remove a real photo. Never throws.
  Future<void> release(String? path) async {
    if (path == null || !isWorkingCopy(path)) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Safe to ignore: the native side sweeps leftovers on the next stage.
    }
  }

  /// Stages [item], runs [run] on the copy, and always deletes the copy.
  ///
  /// When no copy can be made, [onUnavailable] gives the result instead.
  Future<T> useCopy<T>(
    MediaItem? item, {
    required Future<T> Function(String path) run,
    required T Function() onUnavailable,
  }) async {
    final path = await stage(item);
    if (path == null) return onUnavailable();
    try {
      return await run(path);
    } finally {
      await release(path);
    }
  }

  /// Whether [path] looks like a copy this class made.
  static bool isWorkingCopy(String path) {
    final normalized = p.normalize(path);
    return p.basename(p.dirname(normalized)) ==
            AppConstants.toolStagingFolderName &&
        p.extension(normalized).toLowerCase() == '.png';
  }
}
