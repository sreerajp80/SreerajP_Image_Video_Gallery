import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/repositories/database/database_helper.dart';
import 'package:in_sreerajp_imgvidgal/repositories/database/media_dao.dart';
import 'package:in_sreerajp_imgvidgal/services/media/exif_date_backfill_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Answers from a fixed table instead of asking Android.
class _FakeReader extends ExifDateReader {
  final Map<String, int> answers;
  final bool silent;
  int calls = 0;

  _FakeReader(this.answers, {this.silent = false});

  @override
  Future<Map<String, int>> readDates(List<String> uris) async {
    calls++;
    if (silent) return const <String, int>{};
    return <String, int>{for (final uri in uris) uri: answers[uri] ?? 0};
  }
}

MediaItem _photo(int i) {
  final copied = DateTime(2026, 12, 11);
  return MediaItem(
    id: 'p$i',
    path: '/storage/emulated/0/Pictures/p$i.jpg',
    uri: 'content://media/external/images/media/$i',
    displayName: 'p$i.jpg',
    mediaType: MediaType.image,
    mimeType: 'image/jpeg',
    size: 100 + i,
    dateAdded: copied,
    dateModified: copied,
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late DatabaseHelper helper;
  late MediaDao dao;

  setUp(() {
    helper = DatabaseHelper(
      customPath: inMemoryDatabasePath,
      customFactory: databaseFactoryFfi,
    );
    dao = MediaDao(dbHelper: helper);
  });

  tearDown(() => helper.close());

  test('every unread photo is read, in batches', () async {
    await dao.batchUpsertMediaItems([for (var i = 0; i < 5; i++) _photo(i)]);
    final taken = DateTime(2018, 6, 2).millisecondsSinceEpoch;
    final reader = _FakeReader(<String, int>{
      'content://media/external/images/media/0': taken,
      'content://media/external/images/media/3': taken,
    });

    final dated = await ExifDateBackfillService(
      dao: dao,
      reader: reader,
      batchSize: 2,
    ).run();

    expect(dated, 2);
    expect(reader.calls, 3);
    expect(await dao.getPhotosWithUnreadExifDate(), isEmpty);
    expect(
      (await dao.getMediaItemById('p0'))!.effectiveDate,
      DateTime(2018, 6, 2),
    );
  });

  test('a second run reads nothing again', () async {
    await dao.batchUpsertMediaItems([_photo(1)]);
    final reader = _FakeReader(const <String, int>{});
    final service = ExifDateBackfillService(dao: dao, reader: reader);

    await service.run();
    await service.run();

    // The second run finds no unread photo, so Android is not asked again.
    expect(reader.calls, 1);
  });

  test('no answer from Android stops instead of looping', () async {
    await dao.batchUpsertMediaItems([_photo(1)]);
    final reader = _FakeReader(const <String, int>{}, silent: true);

    final dated = await ExifDateBackfillService(dao: dao, reader: reader).run();

    expect(dated, 0);
    expect(reader.calls, 1);
  });
}
