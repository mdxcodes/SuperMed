/// Bounded LRU deduplicator for realtime event IDs.
///
/// WebSocket delivery is at-least-once, so the same event can arrive twice (for
/// example after a reconnect that overlaps with in-flight delivery). Consumers
/// are protected by this set rather than needing to be idempotent themselves.
class EventDeduplicator {
  final int _capacity;
  final Set<String> _seen = <String>{};
  final List<String> _order = <String>[];

  // Note: an initializing formal cannot be used because `_capacity` is private
  // and the parameter is named `capacity` for a readable public API.
  EventDeduplicator({int capacity = 500}) : _capacity = capacity;

  int get size => _seen.length;

  /// Returns true the FIRST time `eventId` is seen, false afterwards.
  bool record(String eventId) {
    if (_seen.contains(eventId)) return false;

    _seen.add(eventId);
    _order.add(eventId);

    while (_order.length > _capacity) {
      final evicted = _order.removeAt(0);
      _seen.remove(evicted);
    }

    return true;
  }

  bool hasSeen(String eventId) => _seen.contains(eventId);

  void clear() {
    _seen.clear();
    _order.clear();
  }
}
