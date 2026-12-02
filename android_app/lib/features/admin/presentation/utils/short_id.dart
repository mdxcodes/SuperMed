/// Small helpers shared by the Admin Command Center screens.
library;

/// A stable short form of an identifier for display.
///
/// Clamps to the string's own length rather than throwing: a short or
/// malformed id must never crash a screen. Real ids are UUIDs, but a value
/// from a fixture, a stale cache or a partially-populated record should degrade
/// gracefully instead of taking down the list.
String shortId(String id, [int maxLength = 8]) {
  if (id.isEmpty) return id;
  return id.length <= maxLength ? id : id.substring(0, maxLength);
}

/// Adds an ellipsis to a truncated short id.
String shortIdEllipsis(String id, [int maxLength = 8]) => '${shortId(id, maxLength)}…';
