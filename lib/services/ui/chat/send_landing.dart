import 'package:flutter/foundation.dart';

/// Phase of a flown send bubble's handoff to its row in the message list.
enum SendLandingPhase {
  /// No bubble is flying or waiting for its row.
  idle,

  /// The bubble is flying from the composer toward its row; the row stays invisible.
  flying,

  /// The bubble has come to rest over its row and is waiting for the row to paint visible underneath it.
  waitingForRow,
}

/// Hands a flown send bubble from [SendAnimation] over to its row in `MessagesView`.
///
/// The row stays hidden while the bubble is in flight ([SendLandingPhase.flying]). When the flight finishes,
/// [SendAnimation] calls [markLanded], which switches the phase to [SendLandingPhase.waitingForRow] so the row paints
/// visible on the next frame. Once that frame completes, the row calls [markRowShown], returning the phase to
/// [SendLandingPhase.idle] so [SendAnimation] tears down the overlay bubble and releases the message list gate.
///
/// That guarantees at least one frame where both are drawn on top of each other (zero blank flash) regardless of how
/// long database prep takes, with no `Future.delayed` timing guesses.
///
/// Fails open: starting a newer flight immediately stops hiding the previous row, and [abandon] (called on dispose or
/// by the gate's watchdog) returns to [SendLandingPhase.idle] immediately so no row can ever stay invisible.
class SendLanding extends ChangeNotifier {
  final Set<String> _guids = {};
  SendLandingPhase _phase = SendLandingPhase.idle;

  SendLandingPhase get phase => _phase;

  bool get isActive => _phase != SendLandingPhase.idle;

  /// Whether [guid] belongs to the currently tracked flight (either flying or waiting for its row).
  bool isTracking(String? guid) => guid != null && _phase != SendLandingPhase.idle && _guids.contains(guid);

  /// Whether [guid]'s row should stay invisible because its bubble is still in flight.
  bool hides(String? guid) => guid != null && _phase == SendLandingPhase.flying && _guids.contains(guid);

  /// Whether [guid]'s row should report [markRowShown] after painting visible.
  bool needsRowShown(String? guid) =>
      guid != null && _phase == SendLandingPhase.waitingForRow && _guids.contains(guid);

  /// Begins tracking a bubble flying to [guid]. Replaces any earlier flight, which immediately reveals its row.
  void start(String guid) {
    _guids
      ..clear()
      ..add(guid);
    _phase = SendLandingPhase.flying;
    notifyListeners();
  }

  /// Follows a temp -> real GUID swap mid-flight. Both GUIDs stay recognised for the remainder of the flight so
  /// neither the row widget (which may not rebuild on a rename) nor the list misses the handoff.
  void renameGuid(String from, String to) {
    if (_phase != SendLandingPhase.idle && _guids.contains(from)) {
      _guids.add(to);
    }
  }

  /// Marks the bubble for [guid] as landed: the row reveals on the next frame and reports back via [markRowShown].
  void markLanded(String guid) {
    if (_phase != SendLandingPhase.flying || !_guids.contains(guid)) return;
    _phase = SendLandingPhase.waitingForRow;
    notifyListeners();
  }

  /// Reports that [guid]'s row has painted visible underneath the landed bubble.
  void markRowShown(String guid) {
    if (_phase != SendLandingPhase.waitingForRow || !_guids.contains(guid)) return;
    _guids.clear();
    _phase = SendLandingPhase.idle;
    notifyListeners();
  }

  /// Resets to [SendLandingPhase.idle], revealing any hidden row and letting the overlay tear down.
  void abandon() {
    if (_phase == SendLandingPhase.idle) return;
    _guids.clear();
    _phase = SendLandingPhase.idle;
    notifyListeners();
  }
}
