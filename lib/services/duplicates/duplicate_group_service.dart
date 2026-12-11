import 'package:flutter/foundation.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/duplicates/screenshot_rules.dart';
import 'package:in_sreerajp_imgvidgal/models/duplicate/duplicate_group.dart';
import 'package:in_sreerajp_imgvidgal/models/duplicate/media_hashes.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/services/duplicates/best_photo_service.dart';
import 'package:in_sreerajp_imgvidgal/services/duplicates/perceptual_hash_service.dart';

/// Sorts a pile of fingerprints into groups of copies.
///
/// Pure: it is handed the items and their hashes and hands back the groups,
/// with no database, no files, and no platform anywhere in between.
class DuplicateGroupService {
  /// Largest pHash distance still counted as the same picture.
  final int pHashThreshold;

  /// Largest dHash distance allowed alongside the pHash match.
  final int dHashThreshold;

  /// How many bit slices a hash is bucketed by.
  final int bandCount;

  /// Picks which copy to keep in each group.
  final BestPhotoService bestPhotoService;

  const DuplicateGroupService({
    this.pHashThreshold = AppConstants.duplicatePHashThreshold,
    this.dHashThreshold = AppConstants.duplicateDHashThreshold,
    this.bandCount = AppConstants.duplicateHashBandCount,
    this.bestPhotoService = const BestPhotoService(),
  });

  /// Builds every duplicate group from [items] and their [hashes].
  ///
  /// Exact groups come first, because they are certain, and their members are
  /// then left out of the similarity pass so one photo never turns up in two
  /// groups. Groups are ordered by how much space they would free, so the
  /// biggest win is at the top of the cleaner.
  List<DuplicateGroup> buildGroups({
    required List<MediaItem> items,
    required Map<String, MediaHashes> hashes,
  }) {
    final byId = <String, MediaItem>{for (final item in items) item.id: item};

    final exact = _buildExactGroups(items, hashes, byId);

    final claimed = <String>{
      for (final group in exact)
        for (final item in group.items) item.id,
    };

    final similar = _buildSimilarGroups(items, hashes, byId, claimed);

    final all = <DuplicateGroup>[...exact, ...similar]
      ..sort((a, b) => b.reclaimableBytes.compareTo(a.reclaimableBytes));
    return all;
  }

  /// Groups files whose bytes are identical.
  ///
  /// A shared SHA-256 is proof, not a guess, so this needs no threshold and
  /// no comparison: same digest, same group.
  List<DuplicateGroup> _buildExactGroups(
    List<MediaItem> items,
    Map<String, MediaHashes> hashes,
    Map<String, MediaItem> byId,
  ) {
    final buckets = <String, List<String>>{};
    for (final item in items) {
      final digest = hashes[item.id]?.sha256;
      if (digest == null || digest.isEmpty) continue;
      buckets.putIfAbsent(digest, () => <String>[]).add(item.id);
    }

    final groups = <DuplicateGroup>[];
    for (final entry in buckets.entries) {
      if (entry.value.length < 2) continue;
      groups.add(
        _makeGroup(
          id: 'exact_${entry.key}',
          kind: DuplicateGroupKind.exact,
          memberIds: entry.value,
          byId: byId,
        ),
      );
    }
    return groups;
  }

  /// Groups pictures that merely look the same.
  ///
  /// Comparing every picture with every other would be quadratic, so each
  /// hash is first bucketed by its bit slices and only pictures sharing a
  /// slice are compared properly. Matches are then gathered by
  /// [cliqueGroups], which turns a burst of five near-identical shots into
  /// one group of five, but never chains different pictures together.
  /// Screenshots are skipped (see `ScreenshotRules`).
  List<DuplicateGroup> _buildSimilarGroups(
    List<MediaItem> items,
    Map<String, MediaHashes> hashes,
    Map<String, MediaItem> byId,
    Set<String> claimed,
  ) {
    final candidates = <String, MediaHashes>{};
    for (final item in items) {
      if (claimed.contains(item.id)) continue;
      // The fingerprint cannot read text, so screenshots of one app screen
      // all look alike. Only exact copies of a screenshot are offered.
      if (ScreenshotRules.isScreenshot(item)) continue;
      final hash = hashes[item.id];
      if (hash == null || !hash.hasPerceptual) continue;
      candidates[item.id] = hash;
    }
    if (candidates.length < 2) return const <DuplicateGroup>[];

    // Bucket by bit slice. The band index is part of the key so a slice value
    // only ever collides with the same slice of another hash.
    final buckets = <String, List<String>>{};
    for (final entry in candidates.entries) {
      final bands = PerceptualHashService.bands(
        entry.value.pHash!,
        bandCount: bandCount,
      );
      for (var i = 0; i < bands.length; i++) {
        buckets.putIfAbsent('$i:${bands[i]}', () => <String>[]).add(entry.key);
      }
    }

    // Every pair that looks the same, as a list of neighbours per picture.
    final neighbours = <String, Set<String>>{};
    final compared = <String>{};
    for (final bucket in buckets.values) {
      if (bucket.length < 2) continue;
      for (var i = 0; i < bucket.length; i++) {
        for (var j = i + 1; j < bucket.length; j++) {
          final a = bucket[i];
          final b = bucket[j];
          // A pair can share more than one slice; compare it only once.
          final key = a.compareTo(b) <= 0 ? '$a|$b' : '$b|$a';
          if (!compared.add(key)) continue;
          if (areSimilar(candidates[a]!, candidates[b]!)) {
            neighbours.putIfAbsent(a, () => <String>{}).add(b);
            neighbours.putIfAbsent(b, () => <String>{}).add(a);
          }
        }
      }
    }

    final groups = <DuplicateGroup>[];
    for (final members in cliqueGroups(neighbours)) {
      groups.add(
        _makeGroup(
          id: 'similar_${members.first}',
          kind: DuplicateGroupKind.similar,
          memberIds: members,
          byId: byId,
        ),
      );
    }
    return groups;
  }

  /// Splits look-alike pairs into groups where *every* member looks like
  /// *every* other member.
  ///
  /// Joining pairs in a chain (A like B, B like C, so A, B and C together)
  /// lets small steps add up: a dozen screenshots that each differ a little
  /// from the next ended up in one group, although the first and the last
  /// were plainly different pictures. Here a picture joins a group only when
  /// it matches all of its members. Ids are handled in sorted order, so the
  /// same input always gives the same groups. Each group lists its members
  /// in sorted order, and groups of one are dropped.
  @visibleForTesting
  static List<List<String>> cliqueGroups(Map<String, Set<String>> neighbours) {
    final ids = neighbours.keys.toList()..sort();
    final assigned = <String>{};
    final result = <List<String>>[];

    for (final seed in ids) {
      if (assigned.contains(seed)) continue;
      final members = <String>[seed];
      final options =
          (neighbours[seed] ?? const <String>{})
              .where((id) => !assigned.contains(id))
              .toList()
            ..sort();
      for (final candidate in options) {
        final links = neighbours[candidate] ?? const <String>{};
        if (members.every(links.contains)) members.add(candidate);
      }
      if (members.length < 2) continue;
      members.sort();
      assigned.addAll(members);
      result.add(members);
    }
    return result;
  }

  /// True when two pictures should be called the same.
  ///
  /// Both hashes have to agree. The DCT hash alone pairs photos that merely
  /// share a layout; the difference hash alone is fooled by a contrast
  /// change. Requiring both cuts nearly all of the false pairs each makes on
  /// its own, at the cost of missing a few genuinely heavy edits, which is
  /// the right way round for a screen that offers to bin photos.
  bool areSimilar(MediaHashes a, MediaHashes b) {
    if (!a.hasPerceptual || !b.hasPerceptual) return false;
    final perceptualDistance = PerceptualHashService.hammingDistance(
      a.pHash!,
      b.pHash!,
    );
    if (perceptualDistance > pHashThreshold) return false;
    final differenceDistance = PerceptualHashService.hammingDistance(
      a.dHash!,
      b.dHash!,
    );
    return differenceDistance <= dHashThreshold;
  }

  DuplicateGroup _makeGroup({
    required String id,
    required DuplicateGroupKind kind,
    required List<String> memberIds,
    required Map<String, MediaItem> byId,
  }) {
    final members = <MediaItem>[
      for (final memberId in memberIds)
        if (byId[memberId] != null) byId[memberId]!,
    ];
    final ordered = bestPhotoService.rank(members);
    return DuplicateGroup(
      id: id,
      kind: kind,
      items: ordered,
      suggestedKeeperId: ordered.first.id,
    );
  }
}
