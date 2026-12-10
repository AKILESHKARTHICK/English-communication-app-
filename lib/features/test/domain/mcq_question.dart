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
  });

  final String id;
  final McqSection section;
  final String question;
  final List<String> options;
  final int correctIndex;
  final String explanation;
  final int marks;

  factory McqQuestion.fromJson(Map<String, dynamic> json) {
    final rawOptions = (json['options'] as List<dynamic>? ?? const <dynamic>[])
        .map((e) => e.toString())
        .toList();

    return McqQuestion(
      id: (json['id'] as String?) ?? '',
      section: McqSection.fromKey((json['section'] as String?) ?? 'grammar'),
      question: (json['question'] as String?) ?? '',
      options: rawOptions,
      correctIndex: (json['correctIndex'] as num?)?.toInt() ?? 0,
      explanation: (json['explanation'] as String?) ?? '',
      marks: (json['marks'] as num?)?.toInt() ?? 1,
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
    };
  }
}
