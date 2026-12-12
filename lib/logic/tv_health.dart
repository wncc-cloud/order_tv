/// phase14 14-F (T1–T3) — pure rules for what the TV tells the people in front of
/// it about its own connection and about the Counter tablet. No Flutter and no
/// Firestore in here, so each rule is unit-tested on its own.
library;

/// T1: the kitchen listener's snapshots coming from the LOCAL CACHE for longer
/// than this means the TV is not hearing the server.
const Duration kOfflineAfterCache = Duration(seconds: 20);

/// T3: the board's `publishedAt` has not changed for this long while everything
/// else looks healthy: nobody is updating the TV.
const Duration kPublisherMissingAfter = Duration(minutes: 5);

/// Is the TV's own connection down?
///
/// Deliberately NOT "no snapshot for 60 s": an idle board sends no snapshots, so
/// that rule would shout "offline" on every quiet afternoon (R49). It is
/// driven instead by
///  (a) the kitchen listener's `isFromCache` staying true for more than
///      [kOfflineAfterCache] ([fromCacheSince] = when it started being true;
///      null while the last snapshot came from the server), or
///  (b) the last heartbeat (every 3 min) failing or timing out ([heartbeatFailed]).
bool isTvOffline({
  required DateTime? fromCacheSince,
  required bool heartbeatFailed,
  required DateTime now,
}) {
  if (heartbeatFailed) return true;
  return fromCacheSince != null && now.difference(fromCacheSince) > kOfflineAfterCache;
}

/// T3: "Counter tablet not updating the TV".
///
/// [publishedAtChangedAt] is when THIS TV last saw the board's `publishedAt`
/// change, by the TV's own stopwatch: never the TV clock against the server's
/// time (device clocks can be minutes off, R47). It is null until a signed board
/// has been seen: a billing app that does not sign the board yet (no
/// `publishedAt`) must not trigger this warning forever. Only while the café is
/// open ([cafeOpen]) and while the TV's own connection is fine.
bool isPublisherMissing({
  required DateTime? publishedAtChangedAt,
  required bool cafeOpen,
  required bool tvOffline,
  required DateTime now,
}) {
  if (publishedAtChangedAt == null || !cafeOpen || tvOffline) return false;
  return now.difference(publishedAtChangedAt) > kPublisherMissingAfter;
}

/// "8:42 pm" (12-hour, lower-case am/pm) for the small "Updated" line.
String formatUpdatedAt(DateTime t) {
  final hour12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  return '$hour12:$minute ${t.hour < 12 ? 'am' : 'pm'}';
}
