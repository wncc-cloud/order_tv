import 'package:flutter/foundation.dart' show listEquals;

/// Parses the `kitchenDisplayEnabled` field of the `public/displayControls`
/// document.
///
/// Fail-open by design: a missing document (`data == null`) or a missing
/// field both mean `true` — the display must keep working if this doc has
/// never been touched. A field that IS present but isn't a bool throws a
/// [FormatException] so the caller can surface it and then fail open.
bool parseKitchenDisplayEnabled(Map<String, dynamic>? data) {
  if (data == null) return true;
  final value = data['kitchenDisplayEnabled'];
  if (value == null) return true;
  if (value is! bool) {
    throw FormatException(
      'expected "kitchenDisplayEnabled" to be a bool, got ${value.runtimeType}',
    );
  }
  return value;
}

/// What the TV shows INSTEAD of the board while it cannot hear the server.
/// Admin sets it in the billing app (`public/displayControls`); the TV keeps the
/// last values on the device because it cannot fetch them while offline.
///
/// [message] empty and [showLoader] false = a blank screen (the red staff dot is
/// always drawn on top). A missing field means the default.
class TvOfflineSettings {
  const TvOfflineSettings({this.message = defaultMessage, this.showLoader = true});

  static const String defaultMessage = 'Updating… please ask at the counter';
  static const int maxMessageLength = 80;

  final String message;
  final bool showLoader;

  static const defaults = TvOfflineSettings();

  bool get isBlank => message.isEmpty && !showLoader;

  @override
  bool operator ==(Object other) =>
      other is TvOfflineSettings && other.message == message && other.showLoader == showLoader;

  @override
  int get hashCode => Object.hash(message, showLoader);
}

/// Fail-open like every other field here: a missing document or field is the
/// default, a wrong-typed field is the default too (the TV must never end up
/// with no screen at all because of a bad value). A present string, even an empty
/// one, is the Admin's choice.
TvOfflineSettings parseTvOfflineSettings(Map<String, dynamic>? data) {
  if (data == null) return TvOfflineSettings.defaults;
  final rawMessage = data['tvOfflineMessage'];
  final rawLoader = data['tvOfflineShowLoader'];
  var message = TvOfflineSettings.defaultMessage;
  if (rawMessage is String) {
    final trimmed = rawMessage.trim();
    message = trimmed.length > TvOfflineSettings.maxMessageLength
        ? trimmed.substring(0, TvOfflineSettings.maxMessageLength)
        : trimmed;
  }
  return TvOfflineSettings(message: message, showLoader: rawLoader is bool ? rawLoader : true);
}

/// The videos the TV streams in a loop while there is no order, set by the
/// Admin in the billing app (`public/displayControls.tvIdleVideos` /
/// `tvIdleVideoSound`; billing_cafe `phase_plan/tv_idle_videos.md`).
/// [urls] empty = the logo, as before.
class TvIdleVideos {
  const TvIdleVideos({this.urls = const [], this.sound = false});

  static const int maxVideos = 10; // firestore.rules allows at most 10
  static const none = TvIdleVideos();

  /// https links, in play order.
  final List<String> urls;

  /// false = muted (the default). true = full app volume; the TV remote sets how loud.
  final bool sound;

  @override
  bool operator ==(Object other) =>
      other is TvIdleVideos && other.sound == sound && listEquals(other.urls, urls);

  @override
  int get hashCode => Object.hash(sound, Object.hashAll(urls));

  @override
  String toString() => 'TvIdleVideos(${urls.length} videos, sound: $sound)';
}

/// Never throws (fail-open like the rest of this document): a missing or
/// wrong-typed field means no videos / muted. Only https strings are kept,
/// trimmed, duplicates dropped, at most [TvIdleVideos.maxVideos].
TvIdleVideos parseTvIdleVideos(Map<String, dynamic>? data) {
  if (data == null) return TvIdleVideos.none;
  final rawUrls = data['tvIdleVideos'];
  final rawSound = data['tvIdleVideoSound'];
  final urls = <String>[];
  if (rawUrls is List) {
    for (final item in rawUrls) {
      if (item is! String) continue;
      final u = item.trim();
      if (!u.startsWith('https://') || urls.contains(u)) continue;
      urls.add(u);
      if (urls.length == TvIdleVideos.maxVideos) break;
    }
  }
  return TvIdleVideos(urls: List.unmodifiable(urls), sound: rawSound is bool ? rawSound : false);
}

/// Decides which `displayControls` snapshots may change the videos on screen.
/// The TV gets the same document again every 3 minutes (the heartbeat re-opens
/// the listener) and on cache/server metadata changes; letting those through
/// would restart the video each time. So:
/// - the same videos as last time are ignored;
/// - an EMPTY list is only believed when it comes from the server: after a
///   re-open the cache copy can arrive first and be empty, which would flash
///   the logo and restart the loop.
class TvIdleVideosGate {
  TvIdleVideos? _last;

  /// The videos to apply now, or null when nothing should change.
  TvIdleVideos? accept(TvIdleVideos incoming, {required bool fromServer}) {
    final last = _last;
    if (incoming.urls.isEmpty && !fromServer && last != null && last.urls.isNotEmpty) return null;
    if (incoming == last) return null;
    _last = incoming;
    return incoming;
  }
}
