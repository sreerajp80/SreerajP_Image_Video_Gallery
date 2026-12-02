import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/errors/app_exception.dart';
import 'package:in_sreerajp_imgvidgal/core/logging/app_logger.dart';
import 'package:in_sreerajp_imgvidgal/models/media/delete_confirm_info.dart';
import 'package:in_sreerajp_imgvidgal/models/media/media_delete_result.dart';
import 'package:in_sreerajp_imgvidgal/models/media/media_permission_status.dart';

// Moved to models so the UI can use it without importing a service (G46).
export 'package:in_sreerajp_imgvidgal/models/media/media_permission_status.dart';
export 'package:in_sreerajp_imgvidgal/models/media/media_delete_result.dart';
export 'package:in_sreerajp_imgvidgal/models/media/delete_confirm_info.dart';

/// A single raw row read from the Android MediaStore.
///
/// This is the transport shape only. [MediaScannerService] maps it into the
/// immutable [MediaItem] domain model.
@immutable
class MediaStoreEntry {
  /// MediaStore `_ID` as a string.
  final String id;

  /// Absolute file path reported by MediaStore (may be empty on newer devices).
  final String path;

  /// `content://` URI used for reading bytes and thumbnails.
  final String uri;

  /// File name including extension.
  final String displayName;

  /// MIME type, e.g. `image/jpeg`.
  final String mimeType;

  /// File size in bytes.
  final int size;

  /// Seconds/milliseconds normalised to milliseconds since epoch.
  final int dateAddedMs;
  final int dateModifiedMs;
  final int? dateTakenMs;

  /// Video duration in milliseconds, null for still images.
  final int? durationMs;

  final int? width;
  final int? height;
  final int orientation;

  /// True when Android says the row exists but its file is gone (a "ghost",
  /// Android 10 only: a file manager deleted the file without telling
  /// MediaStore). Always false on other Android versions.
  final bool fileMissing;

  const MediaStoreEntry({
    required this.id,
    required this.path,
    required this.uri,
    required this.displayName,
    required this.mimeType,
    required this.size,
    required this.dateAddedMs,
    required this.dateModifiedMs,
    this.dateTakenMs,
    this.durationMs,
    this.width,
    this.height,
    this.orientation = 0,
    this.fileMissing = false,
  });

  /// Builds an entry from a platform channel map.
  ///
  /// Throws [MediaScanException] when a required field is missing, so the
  /// scanner can skip that one row and carry on.
  factory MediaStoreEntry.fromPlatformMap(Map<Object?, Object?> map) {
    try {
      final id = map['id']?.toString();
      final uri = map['uri']?.toString();
      final displayName = map['displayName']?.toString();
      if (id == null || id.isEmpty || uri == null || uri.isEmpty) {
        throw const MediaScanException('MediaStore row missing id or uri');
      }
      return MediaStoreEntry(
        id: id,
        path: map['path']?.toString() ?? '',
        uri: uri,
        displayName: (displayName == null || displayName.isEmpty)
            ? 'unknown'
            : displayName,
        mimeType: map['mimeType']?.toString() ?? '',
        size: _asInt(map['size']) ?? 0,
        dateAddedMs: _asInt(map['dateAdded']) ?? 0,
        dateModifiedMs: _asInt(map['dateModified']) ?? 0,
        dateTakenMs: _asInt(map['dateTaken']),
        durationMs: _asInt(map['duration']),
        width: _asInt(map['width']),
        height: _asInt(map['height']),
        orientation: _asInt(map['orientation']) ?? 0,
        fileMissing: map['fileMissing'] == true,
      );
    } on MediaScanException {
      rethrow;
    } catch (e, st) {
      throw MediaScanException(
        'Could not read a MediaStore row',
        cause: e,
        stackTrace: st,
      );
    }
  }

  static int? _asInt(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }
}

/// Where a newly published file ended up.
class PublishedMedia {
  /// Content URI of the new entry.
  final String uri;

  /// On-disk path, when the platform would give one.
  final String? path;

  /// Whether it went into the shared gallery through MediaStore.
  ///
  /// False on Android 9 and below, where there is no way to write to shared
  /// storage without the broad legacy permission this app will not ask for.
  /// The file is then in the app's own external directory instead, and the
  /// screen says so rather than pretending it is in the camera roll.
  final bool usedMediaStore;

  const PublishedMedia({
    required this.uri,
    this.path,
    this.usedMediaStore = true,
  });
}

/// Contract for reading media from the device.
///
/// Injected everywhere so tests can supply a fake without touching Android.
abstract class MediaStoreChannel {
  /// Current media permission state without prompting the user.
  Future<MediaPermissionStatus> checkPermissions();

  /// Prompts for media permissions and returns the resulting state.
  Future<MediaPermissionStatus> requestPermissions();

  /// Total number of images and videos visible to the app.
  Future<int> getMediaCount();

  /// Reads one page of MediaStore rows, newest modification first.
  ///
  /// [sinceDateModifiedMs] limits results to rows modified at or after that
  /// moment, which drives incremental rescans.
  Future<List<MediaStoreEntry>> queryMedia({
    required int offset,
    required int limit,
    int? sinceDateModifiedMs,
  });

  /// Returns JPEG thumbnail bytes for [uri], or null when unavailable.
  Future<Uint8List?> loadThumbnail({
    required String uri,
    required int width,
    required int height,
  });

  /// Reads the original bytes of [uri], or null when unreadable.
  Future<Uint8List?> readBytes(String uri, {int? maxBytes});

  /// Opens the app's system settings page so the user can change permissions.
  Future<void> openAppSettings();

  /// Whether Android will ask before a delete, and the "Manage media" state.
  ///
  /// Never throws: when the answer is unknown it returns
  /// [DeleteConfirmInfo.fallback], so the app asks itself.
  Future<DeleteConfirmInfo> deleteConfirmInfo();

  /// Opens Android's "Media management apps" page for this app (Android 12+),
  /// or the app's settings page when that is missing.
  Future<void> openManageMediaSettings();

  /// Publishes a staged file into the shared gallery.
  ///
  /// Written through MediaStore, so the app can add one file to the user's
  /// pictures without ever holding a permission over the rest of their
  /// storage. Nothing is overwritten: a clashing name is given a new one.
  ///
  /// [relativeDir] may hold one subfolder (`Drishya Sync/Camera`). When
  /// [underPictures] is true a video also goes under Pictures, so a folder
  /// with photos and videos stays one folder.
  Future<PublishedMedia> publishFile({
    required String sourcePath,
    required String displayName,
    required String mimeType,
    required bool isVideo,
    String relativeDir,
    bool underPictures,
  });

  /// Adds a staged photo (or PDF) to shared storage in [relativePath], a full
  /// MediaStore folder such as `DCIM/Camera`.
  ///
  /// Returns null on Android 9 and older, which have no MediaStore folders;
  /// the caller then writes the file itself, as those versions allow.
  ///
  /// Used by the editor, Convert, batch, PDF, GIF and video frame so a new
  /// file lands beside its source, which a plain file write cannot do on
  /// Android 10. A photo's folder must start with `DCIM` or `Pictures`; a
  /// PDF's (`application/pdf`) with `Download`. Android checks both again.
  /// Nothing is overwritten: MediaStore renames a clashing name.
  Future<PublishedMedia?> publishFileTo({
    required String sourcePath,
    required String displayName,
    required String mimeType,
    required String relativePath,
  });

  /// Free space on the shared storage, in bytes, or null when unknown.
  ///
  /// Needs no permission. Used before and during a Wi-Fi receive.
  Future<int?> freeSpaceBytes();

  /// Removes this app's own MediaStore entries whose file no longer exists
  /// (Android 10).
  ///
  /// A file manager on Android 10 can delete a file without telling
  /// MediaStore, which leaves a "ghost" entry behind. Only entries this app
  /// saved are removed (no prompt needed); other apps' ghosts are hidden by
  /// the scanner instead. Returns how many were removed; 0 on other Android
  /// versions, when the safety stop triggered, or on any error.
  Future<int> cleanStaleEntries();

  /// Permanently deletes media items from Android storage via MediaStore.
  ///
  /// On Android 11+ this presents the system confirmation dialog. Returns true
  /// when the deletion succeeded, false when cancelled or rejected.
  Future<bool> deleteMedia({
    required List<String> uris,
    required List<String> paths,
  });

  /// Writes over each file, then deletes it, so undelete tools cannot get it
  /// back.
  ///
  /// [targets] are `(uri, path)` pairs, one per file. Returns one outcome
  /// per target, in the same order.
  ///
  /// Android 11+ shows one "allow modify" prompt for the batch. Android 10
  /// asks once per file. Android 9 and older use WRITE_EXTERNAL_STORAGE.
  /// When the user refuses, nothing is touched and every outcome is
  /// [MediaDeleteOutcome.failed].
  Future<List<MediaDeleteOutcome>> secureDeleteMedia({
    required List<({String uri, String path})> targets,
    required int passes,
  });
}

/// Real [MediaStoreChannel] backed by the Android platform channel.
class PlatformMediaStoreChannel implements MediaStoreChannel {
  final MethodChannel _channel;

  PlatformMediaStoreChannel({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel(AppConstants.mediaStoreChannelName);

  @override
  Future<MediaPermissionStatus> checkPermissions() async {
    final result = await _invoke<String>('hasPermissions');
    return MediaPermissionStatus.fromString(result);
  }

  @override
  Future<MediaPermissionStatus> requestPermissions() async {
    final result = await _invoke<String>('requestPermissions');
    return MediaPermissionStatus.fromString(result);
  }

  @override
  Future<int> getMediaCount() async {
    final result = await _invoke<int>('getMediaCount');
    return result ?? 0;
  }

  @override
  Future<List<MediaStoreEntry>> queryMedia({
    required int offset,
    required int limit,
    int? sinceDateModifiedMs,
  }) async {
    final result = await _invoke<List<Object?>>('queryMedia', <String, Object?>{
      'offset': offset,
      'limit': limit,
      'sinceDateModified': sinceDateModifiedMs,
    });
    if (result == null) return const <MediaStoreEntry>[];

    final entries = <MediaStoreEntry>[];
    for (final row in result) {
      if (row is! Map) continue;
      try {
        entries.add(
          MediaStoreEntry.fromPlatformMap(row.cast<Object?, Object?>()),
        );
      } on MediaScanException {
        // A single unreadable row must never stop the whole scan.
        continue;
      }
    }
    return entries;
  }

  @override
  Future<Uint8List?> loadThumbnail({
    required String uri,
    required int width,
    required int height,
  }) async {
    try {
      return await _invoke<Uint8List>('loadThumbnail', <String, Object?>{
        'uri': uri,
        'width': width,
        'height': height,
      });
    } on MediaScanException {
      // Missing or corrupt media: the caller falls back to a Dart decode.
      return null;
    }
  }

  @override
  Future<Uint8List?> readBytes(String uri, {int? maxBytes}) async {
    try {
      return await _invoke<Uint8List>('readBytes', <String, Object?>{
        'uri': uri,
        'maxBytes': maxBytes,
      });
    } on MediaScanException {
      return null;
    }
  }

  @override
  Future<void> openAppSettings() async {
    await _invoke<void>('openAppSettings');
  }

  @override
  Future<DeleteConfirmInfo> deleteConfirmInfo() async {
    try {
      final raw = await _invoke<Object?>('deleteConfirmInfo');
      return DeleteConfirmInfo.fromPlatform(raw);
    } on AppException {
      return DeleteConfirmInfo.fallback;
    }
  }

  @override
  Future<void> openManageMediaSettings() async {
    await _invoke<void>('openManageMediaSettings');
  }

  @override
  Future<PublishedMedia> publishFile({
    required String sourcePath,
    required String displayName,
    required String mimeType,
    required bool isVideo,
    String relativeDir = AppConstants.syncReceiveDirectoryName,
    bool underPictures = false,
  }) async {
    final result =
        await _invoke<Map<Object?, Object?>>('publishFile', <String, Object?>{
          'sourcePath': sourcePath,
          'displayName': displayName,
          'mimeType': mimeType,
          'isVideo': isVideo,
          'relativeDir': relativeDir,
          'underPictures': underPictures,
        });

    if (result == null) {
      throw const MediaScanException('The file could not be published');
    }
    return PublishedMedia(
      uri: result['uri'] as String? ?? '',
      path: result['path'] as String?,
      usedMediaStore: result['usedMediaStore'] as bool? ?? false,
    );
  }

  @override
  Future<PublishedMedia?> publishFileTo({
    required String sourcePath,
    required String displayName,
    required String mimeType,
    required String relativePath,
  }) async {
    final result =
        await _invoke<Map<Object?, Object?>>('publishFileTo', <String, Object?>{
          'sourcePath': sourcePath,
          'displayName': displayName,
          'mimeType': mimeType,
          'relativePath': relativePath,
        });

    if (result == null) {
      throw const MediaScanException('The file could not be published');
    }
    if (result['supported'] == false) return null;
    return PublishedMedia(
      uri: result['uri'] as String? ?? '',
      path: result['path'] as String?,
      usedMediaStore: result['usedMediaStore'] as bool? ?? true,
    );
  }

  @override
  Future<int?> freeSpaceBytes() async {
    final raw = await _invoke<Object?>('freeSpaceBytes');
    if (raw is! num || raw < 0) return null;
    return raw.toInt();
  }

  @override
  Future<int> cleanStaleEntries() async {
    try {
      final raw = await _invoke<Map<Object?, Object?>>('cleanStaleEntries');
      if (raw == null) return 0;
      if (raw['stopped'] == true) {
        AppLogger.warning(
          'Ghost cleanup stopped: too many entries looked missing',
        );
        return 0;
      }
      final cleaned = raw['cleaned'];
      return cleaned is num && cleaned > 0 ? cleaned.toInt() : 0;
    } catch (error) {
      AppLogger.warning('Ghost cleanup failed', error: error);
      return 0;
    }
  }

  @override
  Future<bool> deleteMedia({
    required List<String> uris,
    required List<String> paths,
  }) async {
    final result = await _invoke<bool>('deleteMedia', <String, Object?>{
      'uris': uris,
      'paths': paths,
    });
    return result ?? false;
  }

  @override
  Future<List<MediaDeleteOutcome>> secureDeleteMedia({
    required List<({String uri, String path})> targets,
    required int passes,
  }) async {
    if (targets.isEmpty) return const <MediaDeleteOutcome>[];
    final result = await _invoke<List<Object?>>(
      'secureDeleteMedia',
      <String, Object?>{
        'items': <Map<String, String>>[
          for (final t in targets)
            <String, String>{'uri': t.uri, 'path': t.path},
        ],
        'passes': passes,
      },
    );
    // A short or missing answer counts the rest as failed: never claim a
    // file is gone without being told so.
    return <MediaDeleteOutcome>[
      for (var i = 0; i < targets.length; i++)
        MediaDeleteOutcome.fromPlatform(
          result != null && i < result.length ? result[i] : null,
        ),
    ];
  }

  Future<T?> _invoke<T>(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e, st) {
      if (e.code == _permissionDeniedCode ||
          e.code == _permissionPermanentCode) {
        throw PermissionDeniedException(
          'Media permission is required to read device media',
          isPermanent: e.code == _permissionPermanentCode,
          cause: e,
          stackTrace: st,
        );
      }
      throw MediaScanException(
        'MediaStore call "$method" failed',
        code: e.code,
        cause: e,
        stackTrace: st,
      );
    } on MissingPluginException catch (e, st) {
      throw MediaScanException(
        'MediaStore channel is not available on this platform',
        code: 'missing_plugin',
        cause: e,
        stackTrace: st,
      );
    }
  }

  static const String _permissionDeniedCode = 'permission_denied';
  static const String _permissionPermanentCode =
      'permission_permanently_denied';
}
