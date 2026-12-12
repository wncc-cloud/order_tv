import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/display_controls.dart';
import '../logic/tv_offline.dart';
import '../models/kitchen_order.dart';

const String kBusinessId = 'why-not-cafe';

/// Capped exponential backoff (seconds) used to resubscribe after a stream
/// hits a terminal error (e.g. `permission-denied`) that Firestore's own
/// transient-network reconnection logic will never recover from on its own.
/// Resets back to the front of this list once a snapshot actually succeeds.
const List<int> kReconnectBackoffSeconds = [2, 4, 8, 16, 32, 60];

/// How often both listeners are force-torn-down and resubscribed from
/// scratch, independent of whether either has ever errored, and how often a
/// heartbeat/telemetry doc is written. This exists for a failure mode the
/// error-driven backoff above can't see: a silent stream stall (the
/// underlying connection dies without Firestore ever calling `onError`) has
/// been observed in the field on some Android TV boxes — one device stuck
/// showing stale orders while an identical device next to it, on the same
/// APK and same document, kept updating fine. A periodic unconditional
/// resubscribe bounds how long any single device can stay stuck, regardless
/// of the specific cause, without depending on an error callback that may
/// never fire.
const Duration kHeartbeatResubscribeInterval = Duration(minutes: 3);

/// Bound on how long a single heartbeat's Firestore calls are allowed to
/// hang before being abandoned. Without this, a wedged connection could make
/// `disableNetwork()`/`enableNetwork()`/the telemetry write themselves hang
/// forever — and since `Timer.periodic` doesn't wait for the previous tick
/// to finish, an unbounded hang plus the `_heartbeatRunning` reentrancy guard
/// below would permanently stop all future heartbeats instead of just
/// skipping one.
const Duration _kHeartbeatCallTimeout = Duration(seconds: 10);

/// Dedupe window for [KitchenFirestoreService._logTvError]. The kitchen/
/// controls resubscribe backoff already caps retries at 60 seconds
/// ([kReconnectBackoffSeconds]), so without a dedupe window a sustained
/// outage would write one near-identical `TV_ERROR` log entry every 60
/// seconds, indefinitely. 5 minutes comfortably exceeds that ceiling, so a
/// long outage collapses into one entry every 5 minutes instead.
const Duration _kTvErrorDedupeWindow = Duration(minutes: 5);

/// Wraps the two `.snapshots()` listeners this screen needs, with automatic
/// resubscription (capped backoff) on terminal stream errors. Firestore's
/// SDK already transparently rides out transient blips (wifi drop, brief
/// server unavailability) without ever calling `onError` — but a silent
/// stall (no error, no more data, ever) is a real failure mode too. On top
/// of that, a single shared heartbeat timer periodically:
///  - forces a transport-level reconnect (`disableNetwork`/`enableNetwork`),
///    since re-adding a listener alone re-registers the callback but not the
///    underlying gRPC connection, which is the thing that's actually been
///    observed wedged in the field;
///  - force-resubscribes both listeners regardless of error state;
///  - writes a best-effort telemetry doc so a stuck device leaves a trace.
class KitchenFirestoreService {
  KitchenFirestoreService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _kitchenSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _controlsSub;
  Timer? _kitchenRetryTimer;
  Timer? _controlsRetryTimer;
  Timer? _heartbeatTimer;
  int _kitchenBackoffIndex = 0;
  int _controlsBackoffIndex = 0;
  bool _disposed = false;
  bool _heartbeatRunning = false;

  /// Set once [startHeartbeat] is called, and never cleared — used by
  /// [logRestartEvent] so the screen can log a restart without needing to
  /// track its own separate copy of the device id.
  String? _deviceId;

  /// Keyed by the first 200 chars of the error message, same coarse-dedupe
  /// shape as `ClientLogRepository._lastLoggedAt` on the billing_cafe side
  /// (`TV_ERROR_LOGS_PLAN.md`) — deliberately coarse, since bounding
  /// worst-case write volume from one repeating error matters more than
  /// per-occurrence fidelity.
  final Map<String, DateTime> _lastTvErrorLoggedAt = {};

  void Function(List<KitchenOrder> orders, bool exists)? _kitchenOnData;
  void Function(Object error)? _kitchenOnStreamError;
  void Function(Object error)? _kitchenOnParseError;

  void Function(TvOfflineSettings settings, bool fromServer)? _controlsOnOfflineSettings;
  void Function(bool enabled, bool exists)? _controlsOnData;
  void Function(Object error)? _controlsOnStreamError;
  void Function(Object error)? _controlsOnParseError;

  /// Timestamp of the last snapshot received on either listener (successful
  /// parse or not — a parse error still means the connection is alive).
  /// `null` until the first snapshot ever arrives. Read by the screen's
  /// staleness watchdog.
  DateTime? lastSnapshotAt;

  // ---- phase14 14-F (T1 / T3) ------------------------------------------------

  DateTime? _fromCacheSince;

  /// When the kitchen listener started delivering CACHE snapshots (null while the
  /// last one came from the server). Repeated cache snapshots do not reset it.
  DateTime? get fromCacheSince => _fromCacheSince;

  /// The last heartbeat's telemetry write failed or timed out.
  bool heartbeatFailed = false;

  /// The board's `publishedAt` as last seen on a SERVER snapshot, and when THIS TV
  /// saw it change (the TV's own clock, never compared with the server's, R47).
  DateTime? lastPublishedAt;
  DateTime? publishedAtChangedAt;

  /// When the KITCHEN listener last received a snapshot that did not come from the
  /// cache (the board gate shows the board again only after this moves).
  DateTime? lastKitchenServerSnapshotAt;

  /// `public/cafeStatus.open`; false until known (T3 stays quiet while unknown).
  bool cafeOpen = false;

  /// `public/cafeStatus` has been read at least once (the ping slows down only
  /// when the café is KNOWN to be closed).
  bool cafeStatusKnown = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _cafeSub;
  Timer? _cafeRetryTimer;
  int _cafeBackoffIndex = 0;

  /// Timestamp/message of the most recent stream or parse error, kept for
  /// telemetry only (cleared on nothing — this is a "last seen" marker, not
  /// a current-error flag).
  DateTime? lastErrorAt;
  String? lastError;

  void listenKitchenDisplay({
    required void Function(List<KitchenOrder> orders, bool exists) onData,
    required void Function(Object error) onStreamError,
    required void Function(Object error) onParseError,
  }) {
    _kitchenOnData = onData;
    _kitchenOnStreamError = onStreamError;
    _kitchenOnParseError = onParseError;
    _subscribeKitchen(onData, onStreamError, onParseError);
  }

  void _subscribeKitchen(
    void Function(List<KitchenOrder> orders, bool exists) onData,
    void Function(Object error) onStreamError,
    void Function(Object error) onParseError,
  ) {
    _kitchenSub?.cancel();
    _kitchenSub = _firestore
        .doc('businesses/$kBusinessId/public/kitchenDisplay')
        .snapshots(includeMetadataChanges: true)
        .listen(
      (snapshot) {
        _kitchenBackoffIndex = 0;
        // A resubscribe (the heartbeat forces one every 3 minutes) always
        // replays the locally cached snapshot immediately, even if the
        // underlying connection is fully wedged and no server round-trip
        // ever succeeds. Only counting server-confirmed snapshots here is
        // what lets the screen's staleness watchdog actually detect a truly
        // dead connection instead of being fooled by that cache replay.
        if (snapshot.metadata.isFromCache) {
          _fromCacheSince ??= DateTime.now();
        } else {
          lastSnapshotAt = DateTime.now();
          lastKitchenServerSnapshotAt = lastSnapshotAt;
          _fromCacheSince = null;
          // T3: has the Counter (or the Kitchen backup) touched the board lately?
          final meta = parseBoardMeta(snapshot.data());
          final at = meta.publishedAt;
          if (at != null && at != lastPublishedAt) {
            lastPublishedAt = at;
            publishedAtChangedAt = DateTime.now();
          }
        }
        try {
          final orders = parseKitchenOrders(snapshot.data());
          onData(orders, snapshot.exists);
        } catch (e) {
          lastErrorAt = DateTime.now();
          lastError = 'kitchen parse: $e';
          if (_deviceId != null) unawaited(_logTvError(_deviceId!, 'kitchen parse: $e'));
          onParseError(e);
          onData(const [], snapshot.exists);
        }
      },
      onError: (Object error) {
        lastErrorAt = DateTime.now();
        lastError = 'kitchen stream: $error';
        if (_deviceId != null) unawaited(_logTvError(_deviceId!, 'kitchen stream: $error'));
        onStreamError(error);
        _scheduleKitchenResubscribe(onData, onStreamError, onParseError);
      },
    );
  }

  void _scheduleKitchenResubscribe(
    void Function(List<KitchenOrder> orders, bool exists) onData,
    void Function(Object error) onStreamError,
    void Function(Object error) onParseError,
  ) {
    if (_disposed) return;
    final delaySeconds = kReconnectBackoffSeconds[
        _kitchenBackoffIndex.clamp(0, kReconnectBackoffSeconds.length - 1)];
    _kitchenBackoffIndex++;
    _kitchenRetryTimer?.cancel();
    _kitchenRetryTimer = Timer(Duration(seconds: delaySeconds), () {
      if (_disposed) return;
      _subscribeKitchen(onData, onStreamError, onParseError);
    });
  }

  /// T3 needs to know whether the café is open (so a closed night is not
  /// reported as "Counter tablet not updating"). One tiny public doc.
  void listenCafeStatus() => _subscribeCafe();

  void _subscribeCafe() {
    _cafeSub?.cancel();
    _cafeSub = _firestore
        .doc('businesses/$kBusinessId/public/cafeStatus')
        .snapshots()
        .listen(
      (snapshot) {
        _cafeBackoffIndex = 0;
        cafeOpen = snapshot.data()?['open'] == true;
        if (!snapshot.metadata.isFromCache || snapshot.exists) cafeStatusKnown = true;
      },
      onError: (Object error) {
        // Unknown: T3 stays quiet. Same capped backoff as the other listeners.
        cafeOpen = false;
        if (_deviceId != null) unawaited(_logTvError(_deviceId!, 'cafeStatus stream: $error'));
        if (_disposed) return;
        final delay = kReconnectBackoffSeconds[
            _cafeBackoffIndex.clamp(0, kReconnectBackoffSeconds.length - 1)];
        _cafeBackoffIndex++;
        _cafeRetryTimer?.cancel();
        _cafeRetryTimer = Timer(Duration(seconds: delay), () {
          if (!_disposed) _subscribeCafe();
        });
      },
    );
  }

  /// T2: resubscribe both listeners RIGHT NOW (no network toggle), used the
  /// moment the TV decides it is offline instead of waiting for the next
  /// 3-minute heartbeat.
  void resubscribeNow() {
    if (_disposed) return;
    final kitchenOnData = _kitchenOnData;
    if (kitchenOnData != null) {
      _kitchenRetryTimer?.cancel();
      _kitchenBackoffIndex = 0;
      _subscribeKitchen(kitchenOnData, _kitchenOnStreamError!, _kitchenOnParseError!);
    }
    final controlsOnData = _controlsOnData;
    if (controlsOnData != null) {
      _controlsRetryTimer?.cancel();
      _controlsBackoffIndex = 0;
      _subscribeControls(controlsOnData, _controlsOnStreamError!, _controlsOnParseError!);
    }
    _subscribeCafe();
  }

  /// One recovery-ladder step in the existing `TV_ERROR` history (T2), e.g. "tv
  /// offline: resubscribed". Best effort, deduped like every other TV_ERROR.
  Future<void> logStep(String message) async {
    final deviceId = _deviceId;
    if (deviceId == null) return;
    await _logTvError(deviceId, message);
  }

  /// Idle videos: only REAL changes reach the screen (see [TvIdleVideosGate]).
  final TvIdleVideosGate _idleVideosGate = TvIdleVideosGate();
  void Function(TvIdleVideos videos)? _controlsOnIdleVideos;

  /// An idle video could not play (bad link, unsupported file, stalled). Goes to
  /// the same `TV_ERROR` log as stream errors, with its 5-minute de-duplication.
  void logIdleVideoProblem(String message) {
    debugPrint('[TV] idle video problem: $message');
    if (_deviceId != null) unawaited(_logTvError(_deviceId!, 'idle video: $message'));
  }

  void listenDisplayControls({
    required void Function(bool enabled, bool exists) onData,
    required void Function(Object error) onStreamError,
    required void Function(Object error) onParseError,
    void Function(TvOfflineSettings settings, bool fromServer)? onOfflineSettings,
    void Function(TvIdleVideos videos)? onIdleVideos,
  }) {
    _controlsOnOfflineSettings = onOfflineSettings;
    _controlsOnIdleVideos = onIdleVideos;
    _controlsOnData = onData;
    _controlsOnStreamError = onStreamError;
    _controlsOnParseError = onParseError;
    _subscribeControls(onData, onStreamError, onParseError);
  }

  void _subscribeControls(
    void Function(bool enabled, bool exists) onData,
    void Function(Object error) onStreamError,
    void Function(Object error) onParseError,
  ) {
    _controlsSub?.cancel();
    _controlsSub = _firestore
        .doc('businesses/$kBusinessId/public/displayControls')
        .snapshots(includeMetadataChanges: true)
        .listen(
      (snapshot) {
        _controlsBackoffIndex = 0;
        if (!snapshot.metadata.isFromCache) {
          lastSnapshotAt = DateTime.now();
        }
        // What to show while offline (never throws: bad values become defaults).
        _controlsOnOfflineSettings?.call(
          parseTvOfflineSettings(snapshot.data()),
          !snapshot.metadata.isFromCache,
        );
        // Idle videos (never throws). The gate drops repeats of the same list
        // (3-min re-opens, metadata snapshots) and an empty cache copy.
        final videos = _idleVideosGate.accept(
          parseTvIdleVideos(snapshot.data()),
          fromServer: !snapshot.metadata.isFromCache,
        );
        if (videos != null) _controlsOnIdleVideos?.call(videos);
        try {
          final enabled = parseKitchenDisplayEnabled(snapshot.data());
          onData(enabled, snapshot.exists);
        } catch (e) {
          lastErrorAt = DateTime.now();
          lastError = 'controls parse: $e';
          if (_deviceId != null) unawaited(_logTvError(_deviceId!, 'controls parse: $e'));
          onParseError(e);
          onData(true, snapshot.exists);
        }
      },
      onError: (Object error) {
        lastErrorAt = DateTime.now();
        lastError = 'controls stream: $error';
        if (_deviceId != null) unawaited(_logTvError(_deviceId!, 'controls stream: $error'));
        onStreamError(error);
        _scheduleControlsResubscribe(onData, onStreamError, onParseError);
      },
    );
  }

  void _scheduleControlsResubscribe(
    void Function(bool enabled, bool exists) onData,
    void Function(Object error) onStreamError,
    void Function(Object error) onParseError,
  ) {
    if (_disposed) return;
    final delaySeconds = kReconnectBackoffSeconds[
        _controlsBackoffIndex.clamp(0, kReconnectBackoffSeconds.length - 1)];
    _controlsBackoffIndex++;
    _controlsRetryTimer?.cancel();
    _controlsRetryTimer = Timer(Duration(seconds: delaySeconds), () {
      if (_disposed) return;
      _subscribeControls(onData, onStreamError, onParseError);
    });
  }

  /// Starts the single shared heartbeat. Must be called after both
  /// [listenKitchenDisplay] and [listenDisplayControls] (or heartbeat ticks
  /// will just skip resubscribing whichever isn't registered yet). Safe to
  /// call more than once — it replaces any existing heartbeat timer rather
  /// than stacking a second one.
  void startHeartbeat({required String deviceId}) {
    _deviceId = deviceId;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(kHeartbeatResubscribeInterval, (_) {
      unawaited(_runHeartbeat(deviceId));
    });
    _pingTimer?.cancel();
    _pingTick = 0;
    _pingTimer = Timer.periodic(kPingEvery, (_) {
      final tick = _pingTick++;
      if (pingDue(tick: tick, cafeKnownClosed: cafeStatusKnown && !cafeOpen)) {
        unawaited(_ping(_deviceId ?? deviceId));
      }
    });
  }

  Timer? _pingTimer;
  int _pingTick = 0;
  bool _pingPending = false;
  DateTime? _lastPingAckAt;

  /// phase14 follow-up: tells the billing app this TV is alive, so the Counter
  /// can show "TV offline" within ~2.5 min. One tiny merge-write of the same
  /// `devices/{id}` doc the 3-minute heartbeat uses (no new rules).
  ///
  /// Quota care (Spark plan): never queued while offline (an offline write would
  /// wait in memory and flush later as a burst), and never more than ONE ping
  /// outstanding: a ping that has not been acknowledged blocks the next one.
  Future<void> _ping(String deviceId) async {
    if (_disposed || _pingPending || _fromCacheSince != null) return;
    _pingPending = true;
    try {
      await _firestore.doc('businesses/$kBusinessId/devices/$deviceId').set({
        'lastHeartbeatAt': FieldValue.serverTimestamp(),
        'lastSnapshotAt': lastSnapshotAt,
        'lastErrorAt': lastErrorAt,
        'lastError': lastError,
      }, SetOptions(merge: true));
      _lastPingAckAt = DateTime.now();
      heartbeatFailed = false; // the server answered
    } catch (e) {
      debugPrint('kitchen ping failed: $e');
    } finally {
      _pingPending = false;
    }
  }

  /// Best-effort log of a stream/parse error into `clientLogs`, tagged
  /// `type: 'TV_ERROR'` — a durable history entry, distinct from the
  /// current-state-only `devices/{deviceId}` heartbeat doc above.
  /// `TV_ERROR_LOGS_PLAN.md` section 2 has the full design rationale (why
  /// this collection, why the dedupe window, why the exact field shape).
  Future<void> _logTvError(String deviceId, String message) async {
    final dedupeKey = message.length > 200 ? message.substring(0, 200) : message;
    final now = DateTime.now();
    // Prune first, same as `ClientLogRepository._pruneExpired` on the
    // billing_cafe side — without this the map grows one entry per distinct
    // error message ever seen, for the life of the process. This kiosk is
    // designed to stay up for weeks/months between restarts, so that matters
    // more here than it does for a web session that reloads far more often.
    _lastTvErrorLoggedAt.removeWhere(
      (_, at) => now.difference(at) >= _kTvErrorDedupeWindow,
    );
    final last = _lastTvErrorLoggedAt[dedupeKey];
    if (last != null && now.difference(last) < _kTvErrorDedupeWindow) return;
    _lastTvErrorLoggedAt[dedupeKey] = now;

    try {
      await _firestore.collection('businesses/$kBusinessId/clientLogs').add({
        'type': 'TV_ERROR',
        'source': 'AndroidTvKioskDisplay',
        'deviceId': deviceId,
        'message': message.length > 2000 ? message.substring(0, 2000) : message,
        'stackTrace': null,
        'userId': null,
        'userEmail': null,
        'userAgent': 'android-tv-kiosk',
        'appUrl': 'android-tv://kitchen-display',
        'flavor': 'production',
        'createdAt': FieldValue.serverTimestamp(),
        'expireAt': Timestamp.fromDate(now.add(const Duration(days: 7))),
        'schemaVersion': 1,
      }).timeout(_kHeartbeatCallTimeout);
    } catch (e) {
      // Best-effort, same reasoning as every other write in this file — a
      // failure to log a bug must never itself become a blocking error.
      debugPrint('kitchen TV_ERROR log write failed: $e');
    }
  }

  /// Called by the screen right before it triggers an app restart (watchdog
  /// or manual long-press) — deliberately `await`ed by the caller, unlike
  /// [_logTvError]'s other call sites, so the write gets a real chance to
  /// reach the server before the process dies moments later.
  Future<void> logRestartEvent(String reason) async {
    final deviceId = _deviceId;
    if (deviceId == null) return; // heartbeat never started — nothing to attribute this to
    await _logTvError(deviceId, 'restart: $reason');
  }

  Future<void> _runHeartbeat(String deviceId) async {
    // Reentrancy guard: if a previous tick is still awaiting a wedged
    // network call when the next tick fires, skip instead of stacking a
    // second concurrent disableNetwork/enableNetwork/resubscribe cycle.
    if (_disposed || _heartbeatRunning) return;
    _heartbeatRunning = true;
    try {
      try {
        final ack = _lastPingAckAt;
        final pingedRecently = ack != null && DateTime.now().difference(ack) < const Duration(seconds: 100);
        if (pingedRecently) {
          // The 60 s ping already reached the server a moment ago: no second
          // write (saves a third of the TV's writes), the server is reachable.
          heartbeatFailed = false;
        } else {
          await _firestore
              .doc('businesses/$kBusinessId/devices/$deviceId')
              .set({
            'lastHeartbeatAt': FieldValue.serverTimestamp(),
            'lastSnapshotAt': lastSnapshotAt,
            'lastErrorAt': lastErrorAt,
            'lastError': lastError,
          }, SetOptions(merge: true)).timeout(_kHeartbeatCallTimeout);
          heartbeatFailed = false;
        }
      } catch (e) {
        heartbeatFailed = true; // T1 (b): the heartbeat itself could not reach the server
        // Telemetry is best-effort — a permission or timeout failure here
        // must never block the reconnect/resubscribe below. Logged (not
        // swallowed silently) so a missing Firestore security rule for this
        // path shows up as "permission-denied" in `adb logcat` instead of
        // just... nothing ever appearing in the devices/ collection.
        debugPrint('kitchen telemetry write failed: $e');
      }
      if (_disposed) return;

      // disableNetwork and enableNetwork are intentionally in separate
      // try/catch blocks: if disableNetwork throws or times out, we must
      // still attempt enableNetwork — otherwise a failure here could leave
      // the SDK's network genuinely disabled with nothing left to turn it
      // back on, which would be worse than doing nothing at all.
      try {
        await _firestore.disableNetwork().timeout(_kHeartbeatCallTimeout);
      } catch (_) {}
      if (_disposed) return;
      try {
        await _firestore.enableNetwork().timeout(_kHeartbeatCallTimeout);
      } catch (_) {}
      if (_disposed) return;

      final kitchenOnData = _kitchenOnData;
      if (kitchenOnData != null) {
        _kitchenRetryTimer?.cancel();
        _kitchenBackoffIndex = 0;
        _subscribeKitchen(
          kitchenOnData,
          _kitchenOnStreamError!,
          _kitchenOnParseError!,
        );
      }

      _subscribeCafe();

      final controlsOnData = _controlsOnData;
      if (controlsOnData != null) {
        _controlsRetryTimer?.cancel();
        _controlsBackoffIndex = 0;
        _subscribeControls(
          controlsOnData,
          _controlsOnStreamError!,
          _controlsOnParseError!,
        );
      }
    } finally {
      _heartbeatRunning = false;
    }
  }

  void dispose() {
    _disposed = true;
    _kitchenSub?.cancel();
    _controlsSub?.cancel();
    _cafeSub?.cancel();
    _cafeRetryTimer?.cancel();
    _kitchenRetryTimer?.cancel();
    _controlsRetryTimer?.cancel();
    _heartbeatTimer?.cancel();
    _pingTimer?.cancel();
  }
}
