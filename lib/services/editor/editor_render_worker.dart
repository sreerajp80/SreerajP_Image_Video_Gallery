import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/edit_session.dart';
import 'package:in_sreerajp_imgvidgal/models/editor/rendered_pixels.dart';
import 'package:in_sreerajp_imgvidgal/services/editor/image_render_pipeline.dart';

/// One background isolate that keeps the editor's working photo decoded and
/// renders previews from it.
///
/// Starting a fresh isolate for every slider move or filter tap meant copying
/// and decoding the photo every time, then encoding a JPEG only for the
/// screen to decode it again. This worker decodes the photo once, keeps it,
/// and sends back raw pixels.
///
/// Each request runs in two steps: a quick draft on a small copy of the
/// photo (about a third of the size), then the sharp picture. A slow phone
/// so shows a change at once instead of after a second or two.
///
/// Only the newest request matters: if several arrive while a render is
/// running, the ones in between are skipped, and a request whose draft is
/// done skips its sharp step when a newer one is waiting.
class EditorRenderWorker {
  final Isolate _isolate;
  final SendPort _toWorker;
  final ReceivePort _fromWorker;
  final StreamSubscription<Object?> _subscription;

  /// Size of the decoded working photo.
  final int width;
  final int height;

  _Job? _inFlight;
  _Job? _pending;
  var _nextId = 0;
  var _closed = false;

  EditorRenderWorker._(
    this._isolate,
    this._toWorker,
    this._fromWorker,
    this._subscription,
    this.width,
    this.height,
  );

  /// Starts the isolate and decodes [sourceBytes] in it.
  ///
  /// Throws [ImageRenderException] when the bytes cannot be decoded; the
  /// isolate is shut down in that case.
  ///
  /// [draftDivisor] sets how much smaller the draft copy is; 1 or less means
  /// no draft step. A photo too small to be worth a draft gets none either.
  static Future<EditorRenderWorker> start(
    Uint8List sourceBytes, {
    int draftDivisor = AppConstants.editorDraftPreviewDivisor,
  }) async {
    final fromWorker = ReceivePort();
    final isolate = await Isolate.spawn(
      _workerMain,
      fromWorker.sendPort,
      onExit: fromWorker.sendPort,
      onError: fromWorker.sendPort,
      debugName: 'editor-render',
    );

    // Every message comes through one listener; what it means depends on how
    // far the start-up has got.
    final handshake = Completer<SendPort>();
    final ready = Completer<List<Object?>>();
    EditorRenderWorker? worker;

    final subscription = fromWorker.listen((message) {
      final started = worker;
      if (started != null) {
        started._onMessage(message);
      } else if (!handshake.isCompleted) {
        if (message is SendPort) {
          handshake.complete(message);
        } else {
          handshake.completeError(
            const ImageRenderException('The render worker did not start'),
          );
        }
      } else if (!ready.isCompleted) {
        if (message is List &&
            message.isNotEmpty &&
            message.first == _readyTag) {
          ready.complete(message);
        } else {
          ready.completeError(
            const ImageRenderException('The photo could not be read'),
          );
        }
      }
    });

    Future<void> shutDown() async {
      await subscription.cancel();
      fromWorker.close();
      isolate.kill(priority: Isolate.immediate);
    }

    final SendPort toWorker;
    try {
      toWorker = await handshake.future;
    } catch (_) {
      await shutDown();
      rethrow;
    }

    toWorker.send(<Object?>[
      _initTag,
      TransferableTypedData.fromList([sourceBytes]),
      draftDivisor,
    ]);

    final List<Object?> size;
    try {
      size = await ready.future;
    } catch (_) {
      await shutDown();
      rethrow;
    }

    return worker = EditorRenderWorker._(
      isolate,
      toWorker,
      fromWorker,
      subscription,
      size[1]! as int,
      size[2]! as int,
    );
  }

  /// Renders [session] on the kept photo: first a quick small draft (when
  /// the photo has one), then the sharp picture.
  ///
  /// The stream ends early, with no more pictures, when a newer request
  /// replaced this one or the worker was closed. It carries an
  /// [ImageRenderException] when a render itself failed.
  Stream<RenderedPixels> renderSteps(
    EditSession session, {
    Uint8List? logoBytes,
    DateTime? captureDate,
  }) {
    final job = _Job(
      id: _nextId++,
      sessionJson: session.toJson(),
      logoBytes: logoBytes,
      captureDate: captureDate,
    );
    if (_closed) {
      job.output.close();
      return job.output.stream;
    }

    if (_inFlight == null) {
      _send(job, draft: true);
    } else {
      // The waiting request is now out of date; only the newest one runs.
      _pending?.output.close();
      _pending = job;
    }
    return job.output.stream;
  }

  /// Renders [session] and resolves to the sharp picture only.
  ///
  /// Resolves to null when a newer request replaced this one before its
  /// sharp step ran, or when the worker was closed. Throws
  /// [ImageRenderException] when the render itself failed.
  Future<RenderedPixels?> render(
    EditSession session, {
    Uint8List? logoBytes,
    DateTime? captureDate,
  }) async {
    RenderedPixels? sharp;
    await for (final pixels in renderSteps(
      session,
      logoBytes: logoBytes,
      captureDate: captureDate,
    )) {
      if (!pixels.isDraft) sharp = pixels;
    }
    return sharp;
  }

  /// Stops the isolate. Waiting requests end with no more pictures.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // Not awaited: a stream nobody listens to would never report "done".
    _inFlight?.output.close();
    _pending?.output.close();
    _inFlight = null;
    _pending = null;
    _toWorker.send(const <Object?>[_closeTag]);
    _isolate.kill();
    await _subscription.cancel();
    _fromWorker.close();
  }

  void _send(_Job job, {required bool draft}) {
    _inFlight = job;
    job.inDraftStep = draft;
    final logo = job.logoBytes;
    _toWorker.send(<Object?>[
      _renderTag,
      job.id,
      job.sessionJson,
      logo == null ? null : TransferableTypedData.fromList([logo]),
      job.captureDate?.millisecondsSinceEpoch,
      draft,
    ]);
  }

  /// Starts the newest waiting request, if there is one.
  void _sendPending() {
    final next = _pending;
    _pending = null;
    if (next != null) _send(next, draft: true);
  }

  void _onMessage(Object? message) {
    if (_closed) return;
    final job = _inFlight;

    // Anything but a known reply (null on exit, an error list on a crash)
    // means the isolate itself stopped.
    final isReply =
        message is List &&
        message.length >= 2 &&
        (message.first == _renderedTag ||
            message.first == _failedTag ||
            message.first == _noDraftTag);
    if (!isReply) {
      _closed = true;
      const failure = ImageRenderException('The render worker stopped');
      for (final waiting in [job, _pending]) {
        if (waiting == null) continue;
        waiting.output.addError(failure);
        waiting.output.close();
      }
      _inFlight = null;
      _pending = null;
      return;
    }

    final reply = message;
    if (job == null || reply[1] != job.id) return;
    _inFlight = null;

    if (reply.first == _failedTag) {
      job.output.addError(
        const ImageRenderException('The preview could not be drawn'),
      );
      job.output.close();
      _sendPending();
      return;
    }

    final wasDraft = job.inDraftStep;
    if (reply.first == _renderedTag) {
      final bytes = (reply[2]! as TransferableTypedData)
          .materialize()
          .asUint8List();
      job.output.add(
        RenderedPixels(
          rgba: bytes,
          width: reply[3]! as int,
          height: reply[4]! as int,
          isDraft: wasDraft,
        ),
      );
    }

    if (wasDraft && _pending == null) {
      // Nothing newer is waiting: now draw the sharp picture.
      _send(job, draft: false);
      return;
    }

    // Either the sharp picture is done, or a newer edit is waiting and this
    // one's sharp step is not worth the wait.
    job.output.close();
    _sendPending();
  }
}

class _Job {
  final int id;
  final String sessionJson;
  final Uint8List? logoBytes;
  final DateTime? captureDate;
  // Closed by EditorRenderWorker when the job ends, is replaced, or the
  // worker closes; the job itself never knows when that is.
  // ignore: close_sinks
  final StreamController<RenderedPixels> output =
      StreamController<RenderedPixels>();

  /// Whether the step now running in the isolate is the draft.
  bool inDraftStep = true;

  _Job({
    required this.id,
    required this.sessionJson,
    required this.logoBytes,
    required this.captureDate,
  });
}

const String _initTag = 'init';
const String _readyTag = 'ready';
const String _failedTag = 'failed';
const String _renderTag = 'render';
const String _renderedTag = 'rendered';
const String _noDraftTag = 'no-draft';
const String _closeTag = 'close';

/// The isolate's side. It must be a top level function.
void _workerMain(SendPort toMain) {
  final inbox = ReceivePort();
  toMain.send(inbox.sendPort);

  const pipeline = ImageRenderPipeline();
  img.Image? base;
  // The small copy the quick draft is drawn from; null when the photo is
  // too small for a draft to save any time.
  img.Image? small;

  inbox.listen((message) {
    if (message is! List || message.isEmpty) return;
    final tag = message.first;

    if (tag == _closeTag) {
      inbox.close();
      return;
    }

    if (tag == _initTag) {
      try {
        final bytes = (message[1]! as TransferableTypedData)
            .materialize()
            .asUint8List();
        final decoded = pipeline.decode(bytes);
        base = decoded;
        final divisor = message.length > 2 ? message[2] as int? ?? 1 : 1;
        final longest = math.max(decoded.width, decoded.height);
        if (divisor > 1 &&
            longest ~/ divisor >= AppConstants.editorDraftPreviewMinSide) {
          small = decoded.width >= decoded.height
              ? img.copyResize(decoded, width: decoded.width ~/ divisor)
              : img.copyResize(decoded, height: decoded.height ~/ divisor);
        }
        toMain.send(<Object?>[_readyTag, decoded.width, decoded.height]);
      } catch (_) {
        // Safe to ignore: the main side reports this as an unreadable photo.
        toMain.send(const <Object?>[_failedTag, -1]);
      }
      return;
    }

    if (tag == _renderTag) {
      final id = message[1]! as int;
      final draft = message.length > 5 && message[5] == true;
      if (draft && small == null) {
        // No draft copy: go straight to the sharp picture.
        toMain.send(<Object?>[_noDraftTag, id]);
        return;
      }
      final kept = draft ? small : base;
      if (kept == null) {
        toMain.send(<Object?>[_failedTag, id]);
        return;
      }
      try {
        final session = EditSession.fromJson(message[2]! as String);
        final logo = message[3] as TransferableTypedData?;
        final captureMs = message[4] as int?;
        final image = pipeline.renderImage(
          kept.clone(),
          session,
          logoBytes: logo?.materialize().asUint8List(),
          captureDate: captureMs == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(captureMs),
        );
        final rgba = pipeline.toRgba(image);
        toMain.send(<Object?>[
          _renderedTag,
          id,
          TransferableTypedData.fromList([rgba]),
          image.width,
          image.height,
        ]);
      } catch (_) {
        // Safe to ignore: one bad render must not end the worker. The main
        // side turns this reply into an error; the screen keeps the last
        // good preview and shows its error state.
        toMain.send(<Object?>[_failedTag, id]);
      }
    }
  });
}
