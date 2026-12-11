import 'package:flutter/services.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/logging/app_logger.dart';
import 'package:in_sreerajp_imgvidgal/repositories/database/media_dao.dart';

/// Reads the date stored inside photos, through Android.
///
/// Android opens each photo through MediaStore and reads only its EXIF
/// header, so this is cheap and needs no extra permission.
class ExifDateReader {
  final MethodChannel _channel;

  ExifDateReader({MethodChannel? channel})
    : _channel =
          channel ?? const MethodChannel(AppConstants.imageToolsChannelName);

  /// The inside date of each photo in [uris], in ms, keyed by URI; 0 when a
  /// photo has none or cannot be read. Empty when Android cannot answer.
  Future<Map<String, int>> readDates(List<String> uris) async {
    if (uris.isEmpty) return const <String, int>{};
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'readExifDates',
        <String, Object>{'uris': uris},
      );
      if (raw == null) return const <String, int>{};
      return <String, int>{
        for (final entry in raw.entries)
          entry.key: (entry.value as num?)?.toInt() ?? 0,
      };
    } on MissingPluginException {
      return const <String, int>{};
    } on PlatformException catch (error) {
      AppLogger.warning('Reading photo dates failed: ${error.code}');
      return const <String, int>{};
    }
  }
}

/// Fills in the date stored inside each photo, in the background.
///
/// The timeline sorts by that date when it exists (see
/// `DatabaseConstants.colMediaExifDateTaken`). Each photo is read once; a
/// changed file is read again because the scan clears its stored value.
class ExifDateBackfillService {
  final MediaDao _dao;
  final ExifDateReader _reader;
  final int _batchSize;

  bool _running = false;

  ExifDateBackfillService({
    required MediaDao dao,
    required ExifDateReader reader,
    int batchSize = AppConstants.exifDateBackfillBatchSize,
  }) : _dao = dao,
       _reader = reader,
       _batchSize = batchSize;

  /// Reads every photo not read yet, a batch at a time.
  ///
  /// Returns how many photos got a real date, so the caller can reload the
  /// timeline only when something moved. A second call while one is running
  /// returns 0 at once. Stops early if Android gives no answer, so a missing
  /// reader can never loop forever.
  Future<int> run() async {
    if (_running) return 0;
    _running = true;
    var dated = 0;
    try {
      while (true) {
        final batch = await _dao.getPhotosWithUnreadExifDate(limit: _batchSize);
        if (batch.isEmpty) break;

        final dates = await _reader.readDates(<String>[
          for (final photo in batch) photo.uri,
        ]);
        if (dates.isEmpty) break;

        dated += await _dao.setExifDates(<String, int>{
          for (final photo in batch) photo.id: dates[photo.uri] ?? 0,
        });
        if (batch.length < _batchSize) break;
      }
    } catch (error, stackTrace) {
      // Safe to stop: the timeline keeps Android's dates, and the next scan
      // picks up where this one ended.
      AppLogger.error(
        'Reading photo dates stopped',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _running = false;
    }
    return dated;
  }
}
