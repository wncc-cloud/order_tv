import 'package:shared_preferences/shared_preferences.dart';

import '../models/display_controls.dart';

const String _kMessageKey = 'tv_offline_message';
const String _kLoaderKey = 'tv_offline_show_loader';
const Duration _kPrefsTimeout = Duration(seconds: 5);

/// The last "what to show while offline" the Admin set, kept on the device because
/// the TV cannot fetch it while offline (config only, never order data).
/// Best effort: any failure means the defaults.
Future<TvOfflineSettings> loadTvOfflineSettings() async {
  try {
    final prefs = await SharedPreferences.getInstance().timeout(_kPrefsTimeout);
    if (!prefs.containsKey(_kMessageKey) && !prefs.containsKey(_kLoaderKey)) {
      return TvOfflineSettings.defaults;
    }
    return TvOfflineSettings(
      message: prefs.getString(_kMessageKey) ?? TvOfflineSettings.defaultMessage,
      showLoader: prefs.getBool(_kLoaderKey) ?? true,
    );
  } catch (_) {
    return TvOfflineSettings.defaults;
  }
}

Future<void> saveTvOfflineSettings(TvOfflineSettings settings) async {
  try {
    final prefs = await SharedPreferences.getInstance().timeout(_kPrefsTimeout);
    await prefs.setString(_kMessageKey, settings.message);
    await prefs.setBool(_kLoaderKey, settings.showLoader);
  } catch (_) {
    // Best effort: the next server snapshot saves it again.
  }
}
