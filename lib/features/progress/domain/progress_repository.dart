import 'progress_models.dart';

/// Repository contract aggregating student analytics from Supabase/Firestore.
abstract class ProgressRepository {
  Future<ProgressReportData> fetchProgressReport({
    required String uid,
    required String studentName,
    required String level,
    required int fallbackStreak,
  });
}
