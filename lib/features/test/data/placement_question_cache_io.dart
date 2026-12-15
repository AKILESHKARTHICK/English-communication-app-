import 'dart:io';

import 'package:path_provider/path_provider.dart';

const String _cacheFileName = 'speakup_placement_questions_cache.json';

Future<String?> readCachedQuestionsJson() async {
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$_cacheFileName');
    if (!await file.exists()) return null;
    return await file.readAsString();
  } catch (_) {
    return null;
  }
}

Future<void> writeCachedQuestionsJson(String payload) async {
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$_cacheFileName');
    await file.writeAsString(payload, flush: true);
  } catch (_) {
    // Fallback to in-memory cache when storage is unavailable (e.g. unit tests).
  }
}
