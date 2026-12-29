/// Pure-Dart global locale state synchronized with `LocaleCubit`.
///
/// Allows `core/`, `domain/`, `data/`, and `cubit/` layers to produce
/// locale-aware labels, money formatting, date/time strings, and error
/// messages without depending on Flutter widgets or `BuildContext`.
class AppLocaleState {
  AppLocaleState._();

  static bool _isEnglish = false;

  static bool get isEnglish => _isEnglish;

  static String get languageCode => _isEnglish ? 'en' : 'ar';

  static void setLanguageCode(String code) {
    _isEnglish = code.toLowerCase().startsWith('en');
  }

  static String tr(String ar, String en) => _isEnglish ? en : ar;
}

/// Shorthand helper for pure-Dart layers to select Arabic or English copy.
String l10n(String ar, String en) => AppLocaleState.tr(ar, en);

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _fourDigits(int value) => value.toString().padLeft(4, '0');

/// Formats a date as `yyyy/MM/dd` (or `yyyy-MM-dd` when [separator] is `-`).
String formatLocalizedDate(DateTime dt, {String separator = '/'}) =>
    '${_fourDigits(dt.year)}$separator${_twoDigits(dt.month)}$separator${_twoDigits(dt.day)}';

/// Formats a 24-hour date-time as `yyyy/MM/dd HH:mm` (or with [dateSeparator]).
String formatLocalizedDateTime24(
  DateTime dt, {
  String dateSeparator = '/',
}) =>
    '${formatLocalizedDate(dt, separator: dateSeparator)} '
    '${_twoDigits(dt.hour)}:${_twoDigits(dt.minute)}';

/// Formats a 12-hour time as `hh:mm ص/م` in Arabic or `hh:mm AM/PM` in English.
String formatLocalizedTime(DateTime dt, {bool? isEnglish}) {
  final en = isEnglish ?? AppLocaleState.isEnglish;
  final isPm = dt.hour >= 12;
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final suffix = en ? (isPm ? 'PM' : 'AM') : (isPm ? 'م' : 'ص');
  return '${_twoDigits(hour12)}:${_twoDigits(dt.minute)} $suffix';
}

/// Formats a 12-hour date-time as `yyyy/MM/dd - hh:mm ص/م` (Arabic) or
/// `yyyy/MM/dd - hh:mm AM/PM` (English).
String formatLocalizedDateTime(
  DateTime dt, {
  bool? isEnglish,
  String dateSeparator = '/',
}) =>
    '${formatLocalizedDate(dt, separator: dateSeparator)} - '
    '${formatLocalizedTime(dt, isEnglish: isEnglish)}';
