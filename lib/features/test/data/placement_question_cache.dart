import 'dart:convert';

import '../domain/mcq_question.dart';
import 'placement_question_cache_stub.dart'
    if (dart.library.io) 'placement_question_cache_io.dart'
    if (dart.library.js_interop) 'placement_question_cache_web.dart'
    as platform_cache;

/// Local cross-platform cache for loaded placement questions so an active
/// assessment survives mid-test connectivity drops or refreshes.
class PlacementQuestionCache {
  PlacementQuestionCache({
    Future<String?> Function()? readRaw,
    Future<void> Function(String payload)? writeRaw,
  })  : _readRaw = readRaw ?? platform_cache.readCachedQuestionsJson,
        _writeRaw = writeRaw ?? platform_cache.writeCachedQuestionsJson;

  final Future<String?> Function()? _readRaw;
  final Future<void> Function(String payload)? _writeRaw;
  List<McqQuestion> _memoryFallback = const <McqQuestion>[];

  Future<void> save(List<McqQuestion> questions) async {
    if (questions.isEmpty) return;
    _memoryFallback = List<McqQuestion>.unmodifiable(questions);
    final encoded = jsonEncode(
      questions.map((q) => q.toJson()).toList(growable: false),
    );
    await _writeRaw?.call(encoded);
  }

  Future<List<McqQuestion>> load() async {
    if (_memoryFallback.isNotEmpty) {
      return _memoryFallback;
    }
    try {
      final raw = await _readRaw?.call();
      if (raw == null || raw.trim().isEmpty) return const <McqQuestion>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <McqQuestion>[];
      final parsed = decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => McqQuestion.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
      _memoryFallback = List<McqQuestion>.unmodifiable(parsed);
      return _memoryFallback;
    } catch (_) {
      return const <McqQuestion>[];
    }
  }
}
