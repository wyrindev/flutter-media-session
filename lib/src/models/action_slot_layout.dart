import 'package:flutter/foundation.dart';
import 'media_action.dart';

/// Represents a customizable action slot layout for system media controls.
///
/// Controls the order and placement of media buttons (such as in Android
/// notification and media card controls), as well as which actions appear in
/// compact view.
@immutable
class ActionSlotLayout {
  /// The ordered list of action slots (up to 5 actions).
  final List<MediaAction> slots;

  /// The indices of actions from [slots] to display in compact mode
  /// (e.g., collapsed Android notification).
  ///
  /// Maximum of 3 indices. If omitted or null, default indices are inferred.
  final List<int>? compactActionIndices;

  /// Creates a new [ActionSlotLayout] with the specified [slots] list.
  ///
  /// [slots] holds at most 5 actions and [compactActionIndices] at most 3
  /// indices (the limits of the Android notification / compact view). Longer
  /// lists are not rejected at runtime for backwards compatibility, but are
  /// truncated by the platform.
  const ActionSlotLayout(
    this.slots, {
    this.compactActionIndices,
  });

  /// Creates an [ActionSlotLayout] from a map of slot indices to [MediaAction].
  ///
  /// Entries are ordered by their key, so the resulting [slots] list is
  /// compacted: with a sparse map such as `{0: a, 2: b}`, `b` ends up at index
  /// 1. [compactActionIndices] refer to the resulting list.
  factory ActionSlotLayout.fromMap(
    Map<int, MediaAction> map, {
    List<int>? compactActionIndices,
  }) {
    final sortedEntries = map.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return ActionSlotLayout(
      sortedEntries.map((e) => e.value).toList(),
      compactActionIndices: compactActionIndices,
    );
  }

  /// Preset for modern symmetrical layout:
  /// `[left (custom1), skipPrevious, playPause, skipNext, right (custom2)]`.
  ///
  /// Default compact indices are the center controls (the positions of
  /// `skipPrevious`, `playPause` and `skipNext` in the resulting list, so
  /// `[1, 2, 3]` when [left] is set and `[0, 1, 2]` when it is not).
  factory ActionSlotLayout.symmetrical({
    MediaAction? left,
    MediaAction skipPrevious = MediaAction.skipToPrevious,
    MediaAction playPause = MediaAction.play,
    MediaAction skipNext = MediaAction.skipToNext,
    MediaAction? right,
    List<int>? compactActionIndices,
  }) {
    final list = <MediaAction>[];
    if (left != null) list.add(left);
    final prevIndex = list.length;
    list.add(skipPrevious);
    final playIndex = list.length;
    list.add(playPause);
    final nextIndex = list.length;
    list.add(skipNext);
    if (right != null) list.add(right);

    return ActionSlotLayout(
      list,
      compactActionIndices:
          compactActionIndices ?? [prevIndex, playIndex, nextIndex],
    );
  }

  /// Preset for legacy sequential layout:
  /// `[skipPrevious, playPause, skipNext, custom1, custom2]`.
  ///
  /// Default compact indices are `[0, 1, 2]`.
  factory ActionSlotLayout.sequential({
    MediaAction skipPrevious = MediaAction.skipToPrevious,
    MediaAction playPause = MediaAction.play,
    MediaAction skipNext = MediaAction.skipToNext,
    MediaAction? custom1,
    MediaAction? custom2,
    List<int>? compactActionIndices,
  }) {
    final list = <MediaAction>[
      skipPrevious,
      playPause,
      skipNext,
      if (custom1 != null) custom1,
      if (custom2 != null) custom2,
    ];

    return ActionSlotLayout(
      list,
      compactActionIndices: compactActionIndices ?? const [0, 1, 2],
    );
  }

  /// Converts the slot layout to a [Map] of slot index to [MediaAction].
  Map<int, MediaAction> toMap() => slots.asMap();

  /// Returns the set of unique [MediaAction]s contained in the slots.
  ///
  /// If either [MediaAction.play] or [MediaAction.pause] is present in the slots,
  /// both are included in the returned set as they represent the dual states of
  /// the playback transport control.
  Set<MediaAction> get allActions {
    final set = slots.toSet();
    if (set.contains(MediaAction.play)) {
      set.add(MediaAction.pause);
    } else if (set.contains(MediaAction.pause)) {
      set.add(MediaAction.play);
    }
    return set;
  }

  /// Serializes this layout for platform channel transmission.
  Map<String, dynamic> toJson() {
    return {
      'slots': slots.map((a) => a.toJson()).toList(),
      if (compactActionIndices != null) 'compactIndices': compactActionIndices,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActionSlotLayout &&
          runtimeType == other.runtimeType &&
          listEquals(slots, other.slots) &&
          listEquals(compactActionIndices, other.compactActionIndices);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(slots),
        compactActionIndices != null
            ? Object.hashAll(compactActionIndices!)
            : null,
      );

  @override
  String toString() =>
      'ActionSlotLayout(slots: $slots, compactActionIndices: $compactActionIndices)';
}
