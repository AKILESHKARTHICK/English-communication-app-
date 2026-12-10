import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<void> sharePdfReportBytes(
  Uint8List bytes, {
  required String studentName,
}) async {
  final tempDir = await getTemporaryDirectory();
  final file = File('${tempDir.path}/speakup_weekly_report.pdf');
  await file.writeAsBytes(bytes, flush: true);

  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[XFile(file.path, mimeType: 'application/pdf')],
      subject: 'SpeakUp Weekly Progress Report',
      text: 'Weekly English training report for $studentName',
    ),
  );
}
