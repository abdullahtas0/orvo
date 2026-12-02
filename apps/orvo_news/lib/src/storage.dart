import 'package:shared_preferences/shared_preferences.dart';

/// Small key-value storage for settings and bookmarks.
abstract interface class KeyValueStore {
  String? getString(String key);
  Future<void> setString(String key, String value);
}

/// [KeyValueStore] backed by shared_preferences (every platform, including
/// the web, where it uses localStorage).
final class PrefsStore implements KeyValueStore {
  PrefsStore._(this._prefs);

  static Future<PrefsStore> open() async => PrefsStore._(
    await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    ),
  );

  final SharedPreferencesWithCache _prefs;

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) =>
      _prefs.setString(key, value);
}

/// [KeyValueStore] in memory, for tests.
final class MemoryStore implements KeyValueStore {
  MemoryStore([Map<String, String>? values]) : values = values ?? {};

  final Map<String, String> values;

  @override
  String? getString(String key) => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;
}
