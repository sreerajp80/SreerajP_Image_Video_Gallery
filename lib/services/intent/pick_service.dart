import 'package:flutter/services.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/core/logging/app_logger.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';

/// Talks to Android when another app opened the gallery to pick an item.
///
/// It only calls methods on the intents channel. It never sets the channel's
/// handler: [MediaIntentService] owns that, for "Open with" links.
class PickService {
  final MethodChannel _channel;

  const PickService({
    MethodChannel channel = const MethodChannel(AppConstants.intentChannelName),
  }) : _channel = channel;

  /// The pick request the app was started with, or null for a normal start.
  /// Never throws: on any failure the app simply starts normally.
  Future<PickRequest?> getInitialPickRequest() async {
    try {
      final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getInitialPickRequest',
      );
      return map == null ? null : PickRequest.fromMap(map);
    } on PlatformException catch (error) {
      AppLogger.warning('Reading the pick request failed: ${error.code}');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Hands [uris] back to the app that asked, and closes this app.
  ///
  /// [mimeTypes] lines up with [uris]. Returns whether Android took them;
  /// never throws. Logs only the error code, never an address.
  Future<bool> finishPick({
    required List<String> uris,
    required List<String> mimeTypes,
  }) async {
    if (uris.isEmpty) return false;
    try {
      final done = await _channel.invokeMethod<bool>(
        'finishPick',
        <String, Object?>{'uris': uris, 'mimeTypes': mimeTypes},
      );
      return done ?? false;
    } on PlatformException catch (error) {
      AppLogger.warning('Returning the picked items failed: ${error.code}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Tells the app that asked that nothing was chosen, and closes this app.
  Future<void> cancelPick() async {
    try {
      await _channel.invokeMethod<bool>('cancelPick');
    } on PlatformException catch (error) {
      AppLogger.warning('Cancelling the pick failed: ${error.code}');
    } on MissingPluginException {
      // Nothing to cancel.
    }
  }
}
