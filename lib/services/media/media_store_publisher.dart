import 'dart:io';
import 'dart:typed_data';

import 'package:in_sreerajp_imgvidgal/services/media/media_store_channel.dart';
import 'package:path/path.dart' as p;

/// Adds new bytes to shared storage through MediaStore (Android 10+).
///
/// Android 10 refuses a plain file write into shared folders such as
/// `DCIM/Camera`, so every feature that makes a new file (the editor,
/// Convert, batch, PDF, GIF, video frame) goes through here. The bytes are
/// staged in the app's own temp folder, handed to
/// [MediaStoreChannel.publishFileTo], and the staged file is always removed
/// afterwards, whether the publish worked or not.
class MediaStorePublisher {
  final MediaStoreChannel _channel;

  /// Where staged files are written before MediaStore takes them.
  final Directory Function() _stagingRoot;

  /// Subfolder of [_stagingRoot] used for staging, one per feature, so a
  /// leftover is easy to trace.
  final String _stagingFolder;

  const MediaStorePublisher(
    this._channel, {
    required Directory Function() stagingRoot,
    required String stagingFolder,
  }) : _stagingRoot = stagingRoot,
       _stagingFolder = stagingFolder;

  /// Publishes [bytes] as [displayName] into [relativePath] (e.g.
  /// `DCIM/Camera`).
  ///
  /// Returns where the file landed, or null on Android 9 and older, where
  /// the caller writes the file itself. Throws if MediaStore refuses.
  Future<String?> publish({
    required Uint8List bytes,
    required String displayName,
    required String mimeType,
    required String relativePath,
  }) async {
    final stagingDirectory = Directory(
      p.join(_stagingRoot().path, _stagingFolder),
    );
    await stagingDirectory.create(recursive: true);
    final staged = File(
      p.join(
        stagingDirectory.path,
        '${DateTime.now().microsecondsSinceEpoch}_$displayName',
      ),
    );

    try {
      await staged.writeAsBytes(bytes, flush: true);
      final published = await _channel.publishFileTo(
        sourcePath: staged.path,
        displayName: displayName,
        mimeType: mimeType,
        relativePath: relativePath,
      );
      if (published == null) return null;
      // MediaStore may rename on a clash; its own path is the true one.
      return published.path ?? p.posix.join(relativePath, displayName);
    } finally {
      // The staged copy has done its job either way. Leaving it would
      // quietly double what every save costs in storage.
      try {
        if (await staged.exists()) await staged.delete();
      } catch (_) {
        // Safe to ignore: the app's temp folder is cleared by Android too.
      }
    }
  }
}
