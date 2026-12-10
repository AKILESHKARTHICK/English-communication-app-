/// Domain model representing an English assessment module.
class PracticeTest {
  const PracticeTest({
    required this.id,
    required this.title,
    required this.questionCount,
  });

  final String id;
  final String title;
  final int questionCount;
}
