/// phase14 follow-up — pure rules for what the TV shows while it cannot hear the
/// server, and how often it tells the billing app it is alive. No Flutter and no
/// Firestore in here, so each rule is unit-tested on its own.
library;

/// Until the first SERVER snapshot has arrived after start-up, show plain black
/// for this long before the "offline" screen: a normal start takes 1–3 s and must
/// not flash a "please ask at the counter" message.
const Duration kStartupQuiet = Duration(seconds: 8);

/// Safety valve: if the TV thinks it is back online but no server snapshot
/// arrives for this long, show the board anyway (the resubscribe every 3 min
/// always brings one when the connection works).
const Duration kAwaitFreshMax = Duration(minutes: 4);

/// How often the TV pings `devices/{id}` while the café is open (or its status is
/// unknown). 60 s keeps a dead TV visible to staff within ~2.5 min for about 720
/// writes per open day per TV.
const Duration kPingEvery = Duration(seconds: 60);

/// While `public/cafeStatus` is KNOWN to be closed, ping only every 5th tick
/// (every 5 min): nobody is watching, and it saves most of the night's writes.
const int kClosedPingEveryTicks = 5;

/// The board is hidden whenever the TV is offline, and stays hidden after the
/// connection comes back until a SERVER snapshot newer than the outage has been
/// received: the TV never shows what it remembers from before the outage (and a
/// freshly started TV never shows its cache).
///
/// Call [update] once a second.
class BoardGate {
  BoardGate({this.startedAt});

  DateTime? startedAt;
  DateTime? _offlineAt;
  bool _awaitingFresh = true; // start-up: nothing is shown until the server answers
  DateTime? _awaitingSince;

  /// True while the board must be hidden.
  bool get hidden => _awaitingFresh;

  /// True when the "offline" screen (message / loader) should be drawn instead of
  /// plain black: hidden, and either the TV was really offline or start-up has
  /// been quiet for [kStartupQuiet].
  bool showOfflineScreen(DateTime now) {
    if (!_awaitingFresh) return false;
    if (_offlineAt != null) return true;
    final started = startedAt;
    return started != null && now.difference(started) >= kStartupQuiet;
  }

  /// [offline]: `isTvOffline(...)`. [lastServerSnapshotAt]: when the kitchen
  /// listener last received a snapshot that did NOT come from the cache.
  /// Returns [hidden].
  bool update({
    required bool offline,
    required DateTime? lastServerSnapshotAt,
    required DateTime now,
  }) {
    startedAt ??= now;
    if (offline) {
      _offlineAt ??= now;
      if (!_awaitingFresh) {
        _awaitingFresh = true;
        _awaitingSince = now;
      }
      _awaitingSince ??= now;
      return true;
    }
    if (_awaitingFresh) {
      final since = _offlineAt ?? startedAt!;
      final fresh = lastServerSnapshotAt != null && lastServerSnapshotAt.isAfter(since);
      final waitedTooLong = _awaitingSince != null && now.difference(_awaitingSince!) >= kAwaitFreshMax;
      if (fresh || waitedTooLong) {
        _awaitingFresh = false;
        _offlineAt = null;
        _awaitingSince = null;
      } else {
        _awaitingSince ??= now;
      }
    }
    return _awaitingFresh;
  }
}

/// Should this 60 s tick write the ping? [tick] counts ticks from 0.
bool pingDue({required int tick, required bool cafeKnownClosed}) =>
    !cafeKnownClosed || tick % kClosedPingEveryTicks == 0;
