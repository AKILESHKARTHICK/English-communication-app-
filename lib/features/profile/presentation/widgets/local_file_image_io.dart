import 'dart:io';

import 'package:flutter/widgets.dart';

Widget? buildLocalFileImage(
  String path, {
  required Widget Function() fallback,
}) {
  final file = File(path);
  if (!file.existsSync()) return null;
  return Image.file(
    file,
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) => fallback(),
  );
}
