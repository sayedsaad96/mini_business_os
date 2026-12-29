import 'package:equatable/equatable.dart';

import '../../../../core/time/business_time_zone.dart';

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

  String get englishName {
    switch (this) {
      case ReportDateFilterType.today:
        return 'Today';
      case ReportDateFilterType.yesterday:
        return 'Yesterday';
      case ReportDateFilterType.thisWeek:
        return 'This Week';
      case ReportDateFilterType.thisMonth:
        return 'This Month';
      case ReportDateFilterType.lastMonth:
        return 'Last Month';
      case ReportDateFilterType.custom:
        return 'Custom Range';
    }
  }

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;
}

class ReportDateRange extends Equatable {
  final ReportDateFilterType type;
  final DateTime startInclusive;
  final DateTime endExclusive;
  final DateTime? _firstDay;
  final DateTime? _lastDay;

  const ReportDateRange({
    required this.type,
    required this.startInclusive,
    required this.endExclusive,
  }) : _firstDay = null,
       _lastDay = null;

  const ReportDateRange._civil(
    this.type,
    this.startInclusive,
    this.endExclusive,
    this._firstDay,
    this._lastDay,
  );

  DateTime get firstDay => _firstDay ?? _calendarDay(startInclusive);
  DateTime get lastDay => _lastDay ?? _calendarDay(endExclusive, dayOffset: -1);

  factory ReportDateRange.fromType(
    ReportDateFilterType type, {
    DateTime? customStart,
    DateTime? customEnd,
    DateTime? nowOverride,
    String? businessTimeZoneId,
  }) {
    final currentInstant = nowOverride ?? DateTime.now();
    final now = businessTimeZoneId == null
        ? currentInstant
        : BusinessTimeZone.dateAt(currentInstant, businessTimeZoneId);
    DateTime civil(DateTime input) => businessTimeZoneId == null
        ? input
        : DateTime.utc(input.year, input.month, input.day);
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
      ReportDateFilterType.custom => _calendarDay(civil(customStart ?? now)),
    };
    final end = switch (type) {
      ReportDateFilterType.yesterday => _calendarDay(now),
      ReportDateFilterType.lastMonth => firstOfMonth,
      ReportDateFilterType.custom => _calendarDay(
        civil(customEnd ?? now),
        dayOffset: 1,
      ),
      _ => _calendarDay(now, dayOffset: 1),
    };
    if (businessTimeZoneId != null) {
      return ReportDateRange._civil(
        type,
        BusinessTimeZone.startOfDay(start, businessTimeZoneId),
        BusinessTimeZone.startOfDay(end, businessTimeZoneId),
        start,
        _calendarDay(end, dayOffset: -1),
      );
    }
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
  List<Object?> get props => [
    type,
    startInclusive,
    endExclusive,
    firstDay,
    lastDay,
  ];
}
