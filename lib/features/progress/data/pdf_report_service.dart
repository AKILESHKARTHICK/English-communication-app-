import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/progress_models.dart';
import 'pdf_share_helper_stub.dart'
    if (dart.library.io) 'pdf_share_helper_io.dart';

/// Generates and shares weekly progress PDF reports.
abstract class PdfReportService {
  Future<Uint8List> buildPdfBytes(ProgressReportData report);
  Future<void> generateAndShareReport(ProgressReportData report);
}

/// Real `pdf` + `share_plus` implementation.
class DevicePdfReportService implements PdfReportService {
  const DevicePdfReportService();

  static final PdfColor _primary = PdfColor.fromInt(0xFF1F3A5F);
  static final PdfColor _teal = PdfColor.fromInt(0xFF2A9D8F);
  static final PdfColor _orange = PdfColor.fromInt(0xFFF4A261);
  static final PdfColor _bgSoft = PdfColor.fromInt(0xFFF7F9FB);
  static final PdfColor _muted = PdfColor.fromInt(0xFF5C5F61);

  @override
  Future<Uint8List> buildPdfBytes(ProgressReportData report) async {
    final doc = pw.Document();
    final now = DateTime.now();
    final dateLabel =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(20),
            decoration: pw.BoxDecoration(
              color: _primary,
              borderRadius: pw.BorderRadius.circular(12),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'SpeakUp Weekly Progress Report',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      '${report.studentName}  |  Level: ${report.level}',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                pw.Text(
                  dateLabel,
                  style: pw.TextStyle(
                    color: _orange,
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 20),
          pw.Row(
            children: [
              _statBox('Speaking Time', report.formattedSpeakingTime),
              pw.SizedBox(width: 12),
              _statBox('Lessons Done', '${report.lessonsCompleted}'),
              pw.SizedBox(width: 12),
              _statBox('Current Streak', '${report.currentStreakDays} days'),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Text(
            'Strengths & Focus Areas',
            style: pw.TextStyle(
              color: _primary,
              fontSize: 15,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 8),
          ...report.skillAreas.map(
            (skill) => pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(skill.label, style: const pw.TextStyle(fontSize: 12)),
                  pw.Text(
                    skill.isFocusArea
                        ? '${skill.percent}% (Focus)'
                        : '${skill.percent}%',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: skill.isFocusArea ? _orange : _teal,
                    ),
                  ),
                ],
              ),
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'Most Mispronounced Words',
            style: pw.TextStyle(
              color: _primary,
              fontSize: 15,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            report.mispronouncedWords.join(', '),
            style: pw.TextStyle(fontSize: 12, color: _muted),
          ),
          pw.SizedBox(height: 20),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: _bgSoft,
              borderRadius: pw.BorderRadius.circular(10),
              border: pw.Border.all(color: _teal, width: 1),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Next Week Focus',
                  style: pw.TextStyle(
                    color: _teal,
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  report.nextWeekFocus,
                  style: const pw.TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  pw.Widget _statBox(String label, String value) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: _bgSoft,
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: pw.TextStyle(fontSize: 10, color: _muted)),
            pw.SizedBox(height: 4),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 14,
                fontWeight: pw.FontWeight.bold,
                color: _primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Future<void> generateAndShareReport(ProgressReportData report) async {
    final bytes = await buildPdfBytes(report);
    await sharePdfReportBytes(bytes, studentName: report.studentName);
  }
}
