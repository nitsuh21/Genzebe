import 'package:intl/intl.dart';

final _moneyFormat = NumberFormat.currency(symbol: 'ETB ', decimalDigits: 2);
final _plainFormat = NumberFormat('#,##0.00');
final _dayFormat = DateFormat('EEE, MMM d');
final _dayYearFormat = DateFormat('MMM d, yyyy');
final _monthFormat = DateFormat('MMMM yyyy');
final _shortMonthFormat = DateFormat('MMM');
final _timeFormat = DateFormat('h:mm a');

/// Formats minor units (cents) as `ETB 1,234.56`.
String formatMinorEtb(int minor) => _moneyFormat.format(minor / 100.0);

/// Formats minor units without the currency symbol: `1,234.56`.
String formatMinorPlain(int minor) => _plainFormat.format(minor / 100.0);

/// Formats with a leading sign, e.g. `+ETB 50.00` / `-ETB 50.00`.
String formatSignedMinorEtb(int minor) {
  final sign = minor < 0 ? '-' : '+';
  return '$sign${formatMinorEtb(minor.abs())}';
}

/// Compact representation for tight UI: `ETB 12.5K`, `ETB 1.2M`.
String formatCompactEtb(int minor) {
  final major = minor / 100.0;
  final absVal = major.abs();
  final sign = major < 0 ? '-' : '';
  if (absVal >= 1000000) {
    return '${sign}ETB ${(absVal / 1000000).toStringAsFixed(absVal >= 10000000 ? 0 : 1)}M';
  }
  if (absVal >= 1000) {
    return '${sign}ETB ${(absVal / 1000).toStringAsFixed(absVal >= 100000 ? 0 : 1)}K';
  }
  return '${sign}ETB ${absVal.toStringAsFixed(0)}';
}

/// Bare short number for chart labels: `28K`, `1.2M`, `450`.
String formatCompactNumber(double major) {
  final absVal = major.abs();
  final sign = major < 0 ? '-' : '';
  if (absVal >= 1000000) {
    return '$sign${(absVal / 1000000).toStringAsFixed(absVal >= 10000000 ? 0 : 1)}M';
  }
  if (absVal >= 1000) {
    return '$sign${(absVal / 1000).toStringAsFixed(absVal >= 100000 ? 0 : 1)}K';
  }
  return '$sign${absVal.toStringAsFixed(0)}';
}

DateTime firstOfMonth(DateTime date) => DateTime(date.year, date.month, 1);

/// `[start, end)` covering the last [months] calendar months up to and
/// including the month of [today] — e.g. 3 months in September = Jul–Sep.
(DateTime, DateTime) trailingMonths(DateTime today, int months) {
  final start = DateTime(today.year, today.month - (months - 1), 1);
  final end = DateTime(today.year, today.month + 1, 1);
  return (start, end);
}

String formatDay(DateTime date) => _dayFormat.format(date);

/// `Dec 1, 2026 – Dec 31, 2026` for `[start, end)`, or the one day.
String formatDayRange(DateTime start, DateTime endExclusive) {
  final last =
      DateTime(endExclusive.year, endExclusive.month, endExclusive.day - 1);
  final from = _dayYearFormat.format(start);
  final to = _dayYearFormat.format(last);
  return from == to ? from : '$from – $to';
}

String formatMonth(DateTime date) => _monthFormat.format(date);

String formatShortMonth(DateTime date) => _shortMonthFormat.format(date);

String formatTime(DateTime date) => _timeFormat.format(date);

/// Human friendly day grouping label.
String relativeDayLabel(DateTime date) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(date.year, date.month, date.day);
  final diff = today.difference(target).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff < 7 && diff > 0) return DateFormat('EEEE').format(date);
  // Without the year, last March would read like this one.
  if (date.year != now.year) return _dayYearFormat.format(date);
  return _dayFormat.format(date);
}
