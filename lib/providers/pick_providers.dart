import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_sreerajp_imgvidgal/core/domain/pick/pick_rules.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/services/intent/pick_service.dart';

/// The channel wrapper for pick requests.
final pickServiceProvider = Provider<PickService>((ref) {
  return const PickService();
});

/// The pick request the app was started with, or null for a normal start.
///
/// It is read once in `main()` before the first frame and overridden there,
/// so the very first screen already knows it is picking: no flash of the
/// normal timeline, and no "Open with" handling while another app waits.
final pickRequestProvider = Provider<PickRequest?>((ref) => null);

/// Whether the app is picking for another app.
final isPickingProvider = Provider<bool>((ref) {
  return ref.watch(pickRequestProvider) != null;
});

/// Hands chosen items back to the app that asked, or cancels.
class PickController {
  final PickService _service;
  final PickRequest? _request;
  final Future<List<MediaItem>> Function(List<String> ids) _loadItems;

  PickController({
    required PickService service,
    required PickRequest? request,
    required Future<List<MediaItem>> Function(List<String> ids) loadItems,
  }) : _service = service,
       _request = request,
       _loadItems = loadItems;

  /// Returns [items] to the other app. Items that may not be picked (trash,
  /// vault, the wrong kind, not a MediaStore row) are left out. Returns false
  /// when nothing was left to send or Android refused.
  Future<bool> finishWith(List<MediaItem> items) async {
    final request = _request;
    if (request == null) return false;

    final allowed = items
        .where((item) => canPickItem(item, request.kind))
        .toList(growable: false);
    if (allowed.isEmpty) return false;
    final sent = request.allowMultiple ? allowed : allowed.take(1).toList();

    return _service.finishPick(
      uris: <String>[for (final item in sent) item.uri!],
      mimeTypes: <String>[for (final item in sent) pickMimeTypeFor(item)],
    );
  }

  /// Returns the items with these ids, in the order given.
  Future<bool> finishWithIds(List<String> ids) async {
    if (ids.isEmpty) return false;
    final items = await _loadItems(ids);
    final byId = <String, MediaItem>{for (final item in items) item.id: item};
    return finishWith(<MediaItem>[
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ]);
  }

  /// Tells the other app nothing was chosen.
  Future<void> cancel() async {
    if (_request == null) return;
    await _service.cancelPick();
  }
}

/// The single [PickController].
final pickControllerProvider = Provider<PickController>((ref) {
  final repository = ref.watch(mediaRepositoryProvider);
  return PickController(
    service: ref.watch(pickServiceProvider),
    request: ref.watch(pickRequestProvider),
    loadItems: repository.getMediaItemsByIds,
  );
});
