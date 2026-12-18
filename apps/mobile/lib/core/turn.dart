// A move can be acknowledged by a newer snapshot or superseded by reconnect.
// Never replay an unacknowledged move against a different revision.
class TurnGuard {
  int? revision;
  int? pending;
  bool begin(int seq) {
    if (pending != null || seq != revision) return false;
    pending = seq;
    return true;
  }

  bool accept(int seq, {bool reconnect = false}) {
    if (seq < 0 ||
        revision != null &&
            (seq < revision! || seq == revision && !reconnect)) {
      return false;
    }
    revision = seq;
    pending = null;
    return true;
  }

  void reject() {
    pending = null;
  }
}
