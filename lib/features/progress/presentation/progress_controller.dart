import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_classifier.dart';
import '../../../core/network/connectivity_service.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../speaking/data/speech_services.dart';
import '../../speaking/presentation/speaking_controller.dart';
import '../data/pdf_report_service.dart';
import '../data/progress_repository_impl.dart';
import '../domain/progress_models.dart';
import '../domain/progress_repository.dart';

final progressRepositoryProvider = Provider<ProgressRepository>((ref) {
  return ProgressRepositoryImpl();
});

final pdfReportServiceProvider = Provider<PdfReportService>((ref) {
  return const DevicePdfReportService();
});

class ProgressUiState {
  const ProgressUiState({
    this.range = ProgressRange.week,
    this.report = const AsyncValue.loading(),
    this.speakingWord,
    this.isExportingPdf = false,
    this.exportError,
  });

  final ProgressRange range;
  final AsyncValue<ProgressReportData> report;
  final String? speakingWord;
  final bool isExportingPdf;
  final String? exportError;

  ProgressUiState copyWith({
    ProgressRange? range,
    AsyncValue<ProgressReportData>? report,
    String? speakingWord,
    bool? isExportingPdf,
    String? exportError,
    bool clearSpeakingWord = false,
    bool clearExportError = false,
  }) {
    return ProgressUiState(
      range: range ?? this.range,
      report: report ?? this.report,
      speakingWord:
          clearSpeakingWord ? null : (speakingWord ?? this.speakingWord),
      isExportingPdf: isExportingPdf ?? this.isExportingPdf,
      exportError:
          clearExportError ? null : (exportError ?? this.exportError),
    );
  }
}

class ProgressController extends StateNotifier<ProgressUiState> {
  ProgressController(this._ref) : super(const ProgressUiState()) {
    load();
  }

  final Ref _ref;

  ProgressRepository get _repo => _ref.read(progressRepositoryProvider);
  PronunciationTtsClient get _tts => _ref.read(pronunciationTtsClientProvider);
  PdfReportService get _pdfService => _ref.read(pdfReportServiceProvider);

  Future<void> load() async {
    final networkStatus = _ref.read(networkStatusServiceProvider);
    state = state.copyWith(report: const AsyncValue.loading());
    try {
      final user = _ref.read(authStateProvider).valueOrNull?.user;
      final data = await _repo.fetchProgressReport(
        uid: user?.uid ?? '',
        studentName: user?.name ?? '',
        level: user?.level ?? 'Unplaced',
        fallbackStreak: user?.streak ?? 0,
      );
      if (!mounted) return;
      state = state.copyWith(report: AsyncValue.data(data));
    } catch (e, st) {
      final classified = await AppErrorClassifier.classifyWithConnectivity(
        e,
        networkStatus: networkStatus,
        context: 'ProgressController.load',
        stackTrace: st,
      );
      if (!mounted) return;
      state = state.copyWith(report: AsyncValue.error(classified, st));
    }
  }

  void setRange(ProgressRange range) {
    if (state.range == range) return;
    state = state.copyWith(range: range);
  }

  Future<void> speakWord(String word) async {
    state = state.copyWith(speakingWord: word);
    try {
      await _tts.speak(word);
    } finally {
      if (mounted) {
        state = state.copyWith(clearSpeakingWord: true);
      }
    }
  }

  /// Generates and shares the PDF report when [isPremium] is true.
  /// Returns `false` if the user is on the free tier so the UI shows the
  /// upgrade prompt.
  Future<bool> downloadAndSharePdf({required bool isPremium}) async {
    if (!isPremium) return false;
    final data = state.report.valueOrNull;
    if (data == null || state.isExportingPdf) return true;

    state = state.copyWith(isExportingPdf: true, clearExportError: true);
    try {
      await _pdfService.generateAndShareReport(data);
      if (mounted) {
        state = state.copyWith(isExportingPdf: false);
      }
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          isExportingPdf: false,
          exportError: 'Could not generate or share PDF report. Try again.',
        );
      }
    }
    return true;
  }
}

final progressControllerProvider =
    StateNotifierProvider<ProgressController, ProgressUiState>((ref) {
  return ProgressController(ref);
});
