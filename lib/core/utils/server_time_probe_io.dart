import 'dart:io';

Future<String?> fetchHttpDateHeader(
  String url,
  Map<String, String> headers,
) async {
  final client = HttpClient();
  try {
    final request = await client
        .openUrl('HEAD', Uri.parse(url))
        .timeout(const Duration(seconds: 4));
    for (final entry in headers.entries) {
      request.headers.set(entry.key, entry.value);
    }
    final response =
        await request.close().timeout(const Duration(seconds: 4));
    await response.drain<void>();
    return response.headers.value('date');
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}
