/// Constants defining database tables, columns, indexes, and schema definitions.
class DatabaseConstants {
  const DatabaseConstants._();

  /// SQLite database filename.
  static const String databaseName = 'gallery_database.db';

  /// Current SQLite database schema version.
  static const int schemaVersion = 11;

  // Table Names
  static const String tableMedia = 'media_items';
  static const String tableAlbums = 'albums';
  static const String tableAlbumMedia = 'album_media_entries';
  static const String tableTags = 'tags';
  static const String tableMediaTags = 'media_tag_entries';
  static const String tableVault = 'vault_items';

  /// Which files were sent to which other phone over Wi-Fi (schema 9).
  static const String tableSyncMarks = 'sync_marks';
  static const String tableMediaSearchFts = 'media_search_fts';

  // Common Columns
  static const String colId = 'id';
  static const String colName = 'name';

  // Media Columns
  static const String colMediaPath = 'path';
  static const String colMediaUri = 'uri';
  static const String colMediaDisplayName = 'display_name';
  static const String colMediaType = 'media_type';
  static const String colMediaMimeType = 'mime_type';
  static const String colMediaSizeBytes = 'size_bytes';
  static const String colMediaDateAdded = 'date_added';
  static const String colMediaDateModified = 'date_modified';
  static const String colMediaDateTaken = 'date_taken';

  /// The date stored inside the photo (EXIF "DateTimeOriginal"), in ms.
  ///
  /// NULL: not read yet. 0: read, and the photo has no such date. A copy
  /// tool can leave Android's own `date_taken` empty or set it to the copy
  /// time, while the photo itself still knows when it was taken. Filled in
  /// the background after a scan; a scan never writes it, and it is cleared
  /// (so read again) when the file changes.
  static const String colMediaExifDateTaken = 'exif_date_taken';
  static const String colMediaDurationMs = 'duration_ms';
  static const String colMediaWidth = 'width';
  static const String colMediaHeight = 'height';
  static const String colMediaOrientation = 'orientation';
  static const String colMediaIsFavorite = 'is_favorite';
  static const String colMediaIsVaulted = 'is_vaulted';
  static const String colMediaIsTrash = 'is_trash';

  /// 1 while Android does not let the app see this item (limited or no media
  /// access). The row and the user's data on it are kept; every list hides it.
  static const String colMediaIsOutOfReach = 'is_out_of_reach';
  static const String colMediaExifJson = 'exif_json';
  static const String colMediaUserNotes = 'user_notes';
  static const String colMediaSha256Hash = 'sha256_hash';
  static const String colMediaPHash = 'p_hash';
  static const String colMediaLatitude = 'latitude';
  static const String colMediaLongitude = 'longitude';
  static const String colMediaAddress = 'address';

  // Album Columns
  static const String colAlbumType = 'album_type';
  static const String colAlbumRelativeFolderPath = 'relative_folder_path';
  static const String colAlbumCoverMediaId = 'cover_media_id';
  static const String colAlbumCoverPath = 'cover_path';
  static const String colAlbumItemCount = 'item_count';
  static const String colAlbumDateCreated = 'date_created';
  static const String colAlbumDateModified = 'date_modified';
  static const String colAlbumIsPinned = 'is_pinned';
  static const String colAlbumSortOrder = 'sort_order';

  // Album Media Junction Columns
  static const String colAlbumMediaAlbumId = 'album_id';
  static const String colAlbumMediaMediaId = 'media_id';
  static const String colAlbumMediaPosition = 'position';
  static const String colAlbumMediaDateAdded = 'date_added';

  // Tag Columns
  static const String colTagColorValue = 'color_value';
  static const String colTagDescription = 'description';
  static const String colTagItemCount = 'item_count';
  static const String colTagDateCreated = 'date_created';

  // Media Tag Junction Columns
  static const String colMediaTagMediaId = 'media_id';
  static const String colMediaTagTagId = 'tag_id';
  static const String colMediaTagDateTagged = 'date_tagged';

  // Vault Columns
  static const String colVaultOriginalPath = 'original_path';
  static const String colVaultOriginalFilename = 'original_filename';
  static const String colVaultEncryptedFilename = 'encrypted_filename';
  static const String colVaultEncryptedThumbnailFilename =
      'encrypted_thumbnail_filename';
  static const String colVaultMediaType = 'media_type';
  static const String colVaultMimeType = 'mime_type';
  static const String colVaultSizeBytes = 'size_bytes';
  static const String colVaultIv = 'iv';

  /// Initialisation vector of the encrypted preview.
  ///
  /// Its own, separate from [colVaultIv]. Each file is encrypted with a fresh
  /// IV, so the payload's cannot decrypt the preview beside it.
  static const String colVaultThumbnailIv = 'thumbnail_iv';
  static const String colVaultAuthTag = 'auth_tag';

  /// How the payload is encrypted: `AppConstants.vaultPayloadFormat*`.
  /// Rows from before schema 10 read as 1, the old format.
  static const String colVaultPayloadFormat = 'payload_format';

  /// The same, for the encrypted preview.
  static const String colVaultThumbnailFormat = 'thumbnail_format';
  static const String colVaultDateVaulted = 'date_vaulted';
  static const String colVaultDateTaken = 'date_taken';
  static const String colVaultWidth = 'width';
  static const String colVaultHeight = 'height';
  static const String colVaultDurationMs = 'duration_ms';
  static const String colVaultTagsJson = 'tags_json';
  static const String colVaultNotes = 'notes';

  // FTS Search Virtual Table Columns
  static const String colFtsMediaId = 'media_id';
  static const String colFtsDisplayName = 'display_name';
  static const String colFtsUserNotes = 'user_notes';
  static const String colFtsTagsContent = 'tags_content';

  // Sync Mark Columns
  static const String colSyncMarkMediaId = 'media_id';

  /// The other phone's random install id.
  static const String colSyncMarkPeerId = 'peer_id';

  /// The file's SHA-256 when it was sent. A file edited later no longer
  /// matches, so it is offered again.
  static const String colSyncMarkSha256 = 'sha256';
  static const String colSyncMarkSizeBytes = 'size_bytes';
  static const String colSyncMarkSentAt = 'sent_at';
  static const String colFtsExifSearchText = 'exif_search_text';
  static const String colFtsAddress = 'address';

  /// The date a photo is sorted, grouped and filtered by, as SQL: the date
  /// inside the photo, then Android's date taken, then the file date. The
  /// same order as `MediaItem.effectiveDate`.
  static String effectiveDateSql([String alias = '']) {
    final p = alias.isEmpty ? '' : '$alias.';
    return 'COALESCE(NULLIF($p$colMediaExifDateTaken, 0), '
        '$p$colMediaDateTaken, $p$colMediaDateModified)';
  }

  /// The SQL condition for a media row the user can see in a list: not in
  /// the vault, not in the trash, and not hidden by limited media access.
  ///
  /// Written once so the album, tag and folder counts all use the same rule
  /// as the screens that open them. [alias] is the table alias, for example
  /// `'m'`, or empty when the query has no alias.
  static String visibleMediaCondition([String alias = '']) {
    final p = alias.isEmpty ? '' : '$alias.';
    return '$p$colMediaIsVaulted = 0 '
        'AND $p$colMediaIsTrash = 0 '
        'AND $p$colMediaIsOutOfReach = 0';
  }
}
