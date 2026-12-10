import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

Future<void> sharePdfReportBytes(
  Uint8List bytes, {
  required String studentName,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[
        XFile.fromData(
          bytes,
          mimeType: 'application/pdf',
          name: 'speakup_weekly_report.pdf',
        ),
      ],
      subject: 'SpeakUp Weekly Progress Report',
      text: 'Weekly English training report for $studentName',
    ),
  );
}
