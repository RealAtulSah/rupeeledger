import 'package:intl/intl.dart';

/// Date range, month key, and friendly label helpers for RupeeLedger.
class DateHelpers {
  DateHelpers._();

  static final DateFormat _monthKeyFormat = DateFormat('yyyy-MM');
  static final DateFormat _monthTitleFormat = DateFormat('MMMM yyyy');
  static final DateFormat _shortDateFormat = DateFormat('d MMM');
  static final DateFormat _fullDateFormat = DateFormat('d MMM yyyy');
  static final DateFormat _timeFormat = DateFormat('h:mm a');

  /// Returns `YYYY-MM` key for [date].
  static String monthKey(DateTime date) => _monthKeyFormat.format(date);

  /// Parses a `YYYY-MM` key into the first day of that month at 00:00:00.
  static DateTime parseMonthKey(String key) {
    final parts = key.split('-');
    if (parts.length != 2) {
      throw FormatException('Invalid month key "$key". Expected YYYY-MM.');
    }
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    return DateTime(year, month, 1);
  }

  static String monthTitle(DateTime date) => _monthTitleFormat.format(date);

  static DateTime startOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static DateTime endOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

  /// Returns Monday 00:00:00 of the week containing [date].
  static DateTime startOfWeek(DateTime date) {
    final normalized = startOfDay(date);
    return normalized.subtract(Duration(days: normalized.weekday - DateTime.monday));
  }

  /// Returns Sunday 23:59:59.999 of the week containing [date].
  static DateTime endOfWeek(DateTime date) {
    final start = startOfWeek(date);
    return endOfDay(start.add(const Duration(days: 6)));
  }

  static DateTime startOfMonth(DateTime date) =>
      DateTime(date.year, date.month, 1);

  static DateTime endOfMonth(DateTime date) =>
      DateTime(date.year, date.month + 1, 0, 23, 59, 59, 999);

  /// Returns `'Today'`, `'Yesterday'`, `'Tomorrow'`, `'d MMM'` (same year), or `'d MMM yyyy'`.
  static String friendlyDateLabel(DateTime date, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final targetDay = startOfDay(date);
    final today = startOfDay(reference);
    final diffDays = targetDay.difference(today).inDays;

    if (diffDays == 0) return 'Today';
    if (diffDays == -1) return 'Yesterday';
    if (diffDays == 1) return 'Tomorrow';
    if (date.year == reference.year) return _shortDateFormat.format(date);
    return _fullDateFormat.format(date);
  }

  static String formatTime(DateTime date) => _timeFormat.format(date);

  static String formatFullDate(DateTime date) => _fullDateFormat.format(date);
}
