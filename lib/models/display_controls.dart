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
