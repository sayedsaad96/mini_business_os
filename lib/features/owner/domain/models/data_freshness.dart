class DataFreshness {
  final DateTime? lastSyncedAt;
  final bool isOnline;
  final bool isLocalOnly;

  const DataFreshness({this.lastSyncedAt, this.isOnline = true})
    : isLocalOnly = false;

  const DataFreshness.local()
    : lastSyncedAt = null,
      isOnline = false,
      isLocalOnly = true;

  factory DataFreshness.now() {
    return DataFreshness(lastSyncedAt: DateTime.now(), isOnline: true);
  }

  factory DataFreshness.offline({DateTime? lastSyncedAt}) {
    return DataFreshness(lastSyncedAt: lastSyncedAt, isOnline: false);
  }

  bool get isLive {
    if (isLocalOnly || !isOnline || lastSyncedAt == null) return false;
    final diff = DateTime.now().difference(lastSyncedAt!);
    return diff.inSeconds < 60;
  }

  String get label {
    if (isLocalOnly) return 'بيانات محلية';
    if (!isOnline) {
      if (lastSyncedAt != null) {
        return 'غير متصل • آخر مزامنة ${_formatTime(lastSyncedAt!)}';
      }
      return 'الفرع غير متصل';
    }

    if (lastSyncedAt == null) {
      return 'لم تتم المزامنة بعد';
    }

    final diff = DateTime.now().difference(lastSyncedAt!);
    if (diff.inSeconds < 60) {
      return 'محدث الآن';
    } else if (diff.inMinutes < 60) {
      final mins = diff.inMinutes;
      if (mins == 1) return 'منذ دقيقة واحدة';
      if (mins == 2) return 'منذ دقيقتين';
      if (mins >= 3 && mins <= 10) return 'منذ $mins دقائق';
      return 'منذ $mins دقيقة';
    } else {
      return 'آخر مزامنة ${_formatTime(lastSyncedAt!)}';
    }
  }

  static String _formatTime(DateTime dt) {
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final period = dt.hour >= 12 ? 'م' : 'ص';
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute $period';
  }
}
