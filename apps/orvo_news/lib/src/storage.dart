import 'package:orvo/persist.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The store for persisted state, backed by shared_preferences (every
/// platform, including the web, where it uses localStorage). Reads are
/// synchronous (its cache), so saved values are there before the first
/// frame.
final class PrefsStore implements PersistStore {
  PrefsStore._(this._prefs);

  static Future<PrefsStore> open() async => PrefsStore._(
    await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    ),
  );

  final SharedPreferencesWithCache _prefs;

  @override
  String? read(String key) => _prefs.getString(key);

  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);
}

/// A store in memory, for tests.
final class MemoryStore implements PersistStore {
  MemoryStore([Map<String, String>? values]) : values = values ?? {};

  final Map<String, String> values;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
