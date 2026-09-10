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
  final DateTime start;
  final DateTime end;

  const ReportDateRange({
    required this.type,
    required this.start,
    required this.end,
  });

  factory ReportDateRange.fromType(
    ReportDateFilterType type, {
    DateTime? customStart,
    DateTime? customEnd,
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();

    switch (type) {
      case ReportDateFilterType.today:
        final start = DateTime(now.year, now.month, now.day);
        final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        return ReportDateRange(type: type, start: start, end: end);

      case ReportDateFilterType.yesterday:
        final yesterday = now.subtract(const Duration(days: 1));
        final start = DateTime(yesterday.year, yesterday.month, yesterday.day);
        final end = DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 59, 59, 999);
        return ReportDateRange(type: type, start: start, end: end);

      case ReportDateFilterType.thisWeek:
        final startOfWeek = DateTime(now.year, now.month, now.day).subtract(Duration(days: (now.weekday % 7)));
        final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        return ReportDateRange(type: type, start: startOfWeek, end: end);

      case ReportDateFilterType.thisMonth:
        final start = DateTime(now.year, now.month, 1);
        final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        return ReportDateRange(type: type, start: start, end: end);

      case ReportDateFilterType.lastMonth:
        final firstDayOfCurrentMonth = DateTime(now.year, now.month, 1);
        final lastDayOfLastMonth = firstDayOfCurrentMonth.subtract(const Duration(days: 1));
        final startOfLastMonth = DateTime(lastDayOfLastMonth.year, lastDayOfLastMonth.month, 1);
        final endOfLastMonth = DateTime(
          lastDayOfLastMonth.year,
          lastDayOfLastMonth.month,
          lastDayOfLastMonth.day,
          23,
          59,
          59,
          999,
        );
        return ReportDateRange(type: type, start: startOfLastMonth, end: endOfLastMonth);

      case ReportDateFilterType.custom:
        final start = customStart ?? DateTime(now.year, now.month, now.day);
        final end = customEnd ?? DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        return ReportDateRange(type: type, start: start, end: end);
    }
  }

  @override
  List<Object?> get props => [type, start, end];
}
