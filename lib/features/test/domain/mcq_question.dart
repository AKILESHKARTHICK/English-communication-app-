import 'dart:math';

/// Supported skill sections for SpeakUp MCQ assessments and lesson quizzes.
enum McqSection {
  pronunciation('pronunciation', 'Pronunciation', 'Choose the right sound:'),
  speaking('speaking', 'Speaking', 'Choose the best response:'),
  grammar('grammar', 'Grammar', 'Choose the correct sentence:'),
  vocabulary('vocabulary', 'Vocabulary', 'Choose the best word:'),
  listening('listening', 'Listening', 'Choose the accurate meaning:');

  const McqSection(this.key, this.label, this.promptHint);

  final String key;
  final String label;
  final String promptHint;

  static McqSection fromKey(String raw) {
    final normalized = raw.trim().toLowerCase();
    return McqSection.values.firstWhere(
      (section) => section.key == normalized,
      orElse: () => McqSection.grammar,
    );
  }
}

/// Immutable MCQ question entity used across placement tests and lesson quizzes.
class McqQuestion {
  const McqQuestion({
    required this.id,
    required this.section,
    required this.question,
    required this.options,
    required this.correctIndex,
    required this.explanation,
    required this.marks,
    this.audioText,
  });

  final String id;
  final McqSection section;
  final String question;
  final List<String> options;
  final int correctIndex;
  final String explanation;
  final int marks;
  final String? audioText;

  factory McqQuestion.fromJson(Map<String, dynamic> json) {
    final rawOptions = (json['options'] as List<dynamic>? ?? const <dynamic>[])
        .map((e) => e.toString())
        .toList();
    final rawAudio =
        (json['audioText'] ?? json['audio_text'])?.toString().trim();

    return McqQuestion(
      id: (json['id'] as String?) ?? '',
      section: McqSection.fromKey((json['section'] as String?) ?? 'grammar'),
      question: (json['question'] as String?) ?? '',
      options: rawOptions,
      correctIndex: (json['correctIndex'] as num?)?.toInt() ?? 0,
      explanation: (json['explanation'] as String?) ?? '',
      marks: (json['marks'] as num?)?.toInt() ?? 1,
      audioText: (rawAudio != null && rawAudio.isNotEmpty) ? rawAudio : null,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'section': section.key,
      'question': question,
      'options': options,
      'correctIndex': correctIndex,
      'explanation': explanation,
      'marks': marks,
      if (audioText != null && audioText!.isNotEmpty) 'audioText': audioText,
    };
  }
}

/// Orders placement questions by section (`pronunciation`, `speaking`,
/// `grammar`, `vocabulary`, `listening`), shuffles questions within each section,
/// and preserves every question's option order intact.
abstract final class PlacementQuestionOrderer {
  static const List<McqSection> sectionSequence = <McqSection>[
    McqSection.pronunciation,
    McqSection.speaking,
    McqSection.grammar,
    McqSection.vocabulary,
    McqSection.listening,
  ];

  static List<McqQuestion> orderAndShuffleBySection(
    List<McqQuestion> raw, {
    Random? random,
  }) {
    if (raw.isEmpty) return const <McqQuestion>[];
    final rng = random ?? Random();
    final buckets = <McqSection, List<McqQuestion>>{
      for (final section in sectionSequence) section: <McqQuestion>[],
    };

    for (final question in raw) {
      buckets[question.section]?.add(question);
    }

    final ordered = <McqQuestion>[];
    for (final section in sectionSequence) {
      final list = buckets[section]!;
      list.shuffle(rng);
      ordered.addAll(list);
    }
    return List<McqQuestion>.unmodifiable(ordered);
  }
}
