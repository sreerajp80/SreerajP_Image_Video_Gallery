/// What another app asked the user to choose.
enum PickKind {
  /// Photos only (`image/*`).
  image,

  /// Videos only (`video/*`).
  video,

  /// Photos and videos.
  any;

  /// Reads the value Kotlin sends. Anything unknown means [any], which is
  /// the safe reading: the caller still only gets what the user taps.
  static PickKind fromName(String? value) {
    for (final kind in PickKind.values) {
      if (kind.name == value) return kind;
    }
    return PickKind.any;
  }
}

/// A request from another app (WhatsApp, a browser upload button and so on)
/// to choose photos or videos from this gallery.
///
/// It exists only when Android started the app with `ACTION_GET_CONTENT` or
/// `ACTION_PICK`. A normal start has no request.
class PickRequest {
  /// The kind of item the other app can take.
  final PickKind kind;

  /// Whether the other app takes several items at once.
  final bool allowMultiple;

  const PickRequest({required this.kind, this.allowMultiple = false});

  /// Reads the map sent by `IntentChannelHandler.getInitialPickRequest`.
  factory PickRequest.fromMap(Map<dynamic, dynamic> map) => PickRequest(
    kind: PickKind.fromName(map['kind']?.toString()),
    allowMultiple: map['allowMultiple'] == true,
  );

  PickRequest copyWith({PickKind? kind, bool? allowMultiple}) => PickRequest(
    kind: kind ?? this.kind,
    allowMultiple: allowMultiple ?? this.allowMultiple,
  );

  @override
  bool operator ==(Object other) =>
      other is PickRequest &&
      other.kind == kind &&
      other.allowMultiple == allowMultiple;

  @override
  int get hashCode => Object.hash(kind, allowMultiple);
}
