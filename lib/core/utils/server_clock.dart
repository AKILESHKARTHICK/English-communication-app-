import '../supabase/supabase_bootstrap.dart';
import 'server_time_probe_stub.dart'
    if (dart.library.io) 'server_time_probe_io.dart' as time_probe;

/// Authoritative Asia/Kolkata (`UTC+05:30`) clock backed by server timestamps
/// so device clock manipulation cannot forge daily plans or streaks.
abstract final class ServerClock {
  static const Duration istOffset = Duration(hours: 5, minutes: 30);

  /// Converts any [dateTime] to `Asia/Kolkata` wall-clock components stored in
  /// a UTC-tagged [DateTime] (so `.year/.month/.day/.hour` reflect IST).
  static DateTime toAsiaKolkata(DateTime dateTime) {
    final shifted = dateTime.toUtc().add(istOffset);
    return DateTime.utc(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
    );
  }

  /// Formats [dateTime] in `Asia/Kolkata` as `YYYY-MM-DD`.
  static String formatIstDateKey(DateTime dateTime) {
    final ist = toAsiaKolkata(dateTime);
    final y = ist.year.toString().padLeft(4, '0');
    final m = ist.month.toString().padLeft(2, '0');
    final d = ist.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Parses an RFC-1123 HTTP `Date` header (e.g., `Thu, 10 Dec 2026 02:45:00 GMT`)
  /// without importing `dart:io`, ensuring Web compatibility.
  static DateTime? parseHttpDateHeader(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    final match = RegExp(
      r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
    ).firstMatch(header.trim());
    if (match == null) return null;

    const months = <String, int>{
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };

    final day = int.tryParse(match.group(1)!);
    final month = months[match.group(2)!.toLowerCase()];
    final year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final second = int.tryParse(match.group(6)!);
    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }

    return DateTime.utc(year, month, day, hour, minute, second);
  }

  /// Queries the backend server for the current UTC time and returns its
  /// `Asia/Kolkata` equivalent. Falls back to device UTC converted to IST
  /// only when offline or in unit tests.
  static Future<DateTime> fetchNowIst() async {
    if (SupabaseBootstrap.isInitialized && SupabaseConfig.url.isNotEmpty) {
      // 1. Try server_now_utc RPC if deployed via schema.sql.
      try {
        final raw = await SupabaseBootstrap.client.rpc<dynamic>('server_now_utc');
        if (raw is String) {
          final parsed = DateTime.tryParse(raw);
          if (parsed != null) return toAsiaKolkata(parsed);
        }
      } catch (_) {}

      // 2. Fallback: read authoritative HTTP Date header from Supabase gateway.
      final header = await time_probe.fetchHttpDateHeader(
        '${SupabaseConfig.url}/auth/v1/settings',
        <String, String>{
          'apikey': SupabaseConfig.publishableKey.trim(),
        },
      );
      final parsed = parseHttpDateHeader(header);
      if (parsed != null) return toAsiaKolkata(parsed);
    }

    return toAsiaKolkata(DateTime.now().toUtc());
  }
}
