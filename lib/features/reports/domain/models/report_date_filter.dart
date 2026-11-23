import 'package:equatable/equatable.dart';

enum ReportDateFilterType {
  today,
  yesterday,
  thisWeek,
  thisMonth,
  lastMonth,
  custom,
}

extension ReportDateFilterTypeX on ReportDateFilterType {
  String get arabicName {
    switch (this) {
      case ReportDateFilterType.today:
        return 'اليوم';
      case ReportDateFilterType.yesterday:
        return 'أمس';
      case ReportDateFilterType.thisWeek:
        return 'هذا الأسبوع';
      case ReportDateFilterType.thisMonth:
        return 'هذا الشهر';
      case ReportDateFilterType.lastMonth:
        return 'الشهر الماضي';
      case ReportDateFilterType.custom:
        return 'فترة مخصصة';
    }
  }
}

class ReportDateRange extends Equatable {
  final ReportDateFilterType type;
  final DateTime startInclusive;
  final DateTime endExclusive;

  const ReportDateRange({
    required this.type,
    required this.startInclusive,
    required this.endExclusive,
  });

  DateTime get lastDay => _calendarDay(endExclusive, dayOffset: -1);

  factory ReportDateRange.fromType(
    ReportDateFilterType type, {
    DateTime? customStart,
    DateTime? customEnd,
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    final firstOfMonth = _calendarDay(now, day: 1);
    final start = switch (type) {
      ReportDateFilterType.today => _calendarDay(now),
      ReportDateFilterType.yesterday => _calendarDay(now, dayOffset: -1),
      ReportDateFilterType.thisWeek => _calendarDay(
        now,
        dayOffset: -(now.weekday % 7),
      ),
      ReportDateFilterType.thisMonth => firstOfMonth,
      ReportDateFilterType.lastMonth => _calendarDay(
        now,
        day: 1,
        monthOffset: -1,
      ),
      ReportDateFilterType.custom => _calendarDay(customStart ?? now),
    };
    final end = switch (type) {
      ReportDateFilterType.yesterday => _calendarDay(now),
      ReportDateFilterType.lastMonth => firstOfMonth,
      ReportDateFilterType.custom => _calendarDay(
        customEnd ?? now,
        dayOffset: 1,
      ),
      _ => _calendarDay(now, dayOffset: 1),
    };
    return ReportDateRange(
      type: type,
      startInclusive: start,
      endExclusive: end,
    );
  }

  static DateTime _calendarDay(
    DateTime date, {
    int? day,
    int dayOffset = 0,
    int monthOffset = 0,
  }) {
    final month = date.month + monthOffset;
    final dayOfMonth = (day ?? date.day) + dayOffset;
    return date.isUtc
        ? DateTime.utc(date.year, month, dayOfMonth)
        : DateTime(date.year, month, dayOfMonth);
  }

  @override
  List<Object?> get props => [type, startInclusive, endExclusive];
}
