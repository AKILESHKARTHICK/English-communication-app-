import 'dart:js_interop';

@JS('window.localStorage.getItem')
external String? _localStorageGetItem(String key);

@JS('window.localStorage.setItem')
external void _localStorageSetItem(String key, String value);

const String _cacheStorageKey = 'speakup_placement_questions_cache_v1';

Future<String?> readCachedQuestionsJson() async {
  try {
    return _localStorageGetItem(_cacheStorageKey);
  } catch (_) {
    return null;
  }
}

Future<void> writeCachedQuestionsJson(String payload) async {
  try {
    _localStorageSetItem(_cacheStorageKey, payload);
  } catch (_) {
    // In-memory cache remains active even if localStorage is restricted.
  }
}
