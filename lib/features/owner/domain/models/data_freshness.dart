enum DataFreshnessState { live, stale, incomplete, offline, local }

class DataFreshness {
  final DateTime? lastSyncedAt;
  final bool isOnline;
  final bool isLocalOnly;
  final DataFreshnessState? _explicitState;
  final int staleBranchCount;
  final int incompleteBranchCount;

  const DataFreshness({
    this.lastSyncedAt,
    this.isOnline = true,
    DataFreshnessState? state,
    this.staleBranchCount = 0,
    this.incompleteBranchCount = 0,
  }) : isLocalOnly = state == DataFreshnessState.local,
       _explicitState = state;

  const DataFreshness.local()
    : lastSyncedAt = null,
      isOnline = false,
      isLocalOnly = true,
      _explicitState = DataFreshnessState.local,
      staleBranchCount = 0,
      incompleteBranchCount = 0;

  const DataFreshness.stale({
    this.lastSyncedAt,
    this.staleBranchCount = 1,
    this.incompleteBranchCount = 0,
  }) : isOnline = true,
       isLocalOnly = false,
       _explicitState = DataFreshnessState.stale;

  const DataFreshness.incomplete({
    this.lastSyncedAt,
    this.staleBranchCount = 0,
    this.incompleteBranchCount = 1,
  }) : isOnline = true,
       isLocalOnly = false,
       _explicitState = DataFreshnessState.incomplete;

  factory DataFreshness.now() {
    return DataFreshness(
      lastSyncedAt: DateTime.now(),
      isOnline: true,
      state: DataFreshnessState.live,
    );
  }

  const DataFreshness.offline({
    this.lastSyncedAt,
    this.staleBranchCount = 0,
    this.incompleteBranchCount = 0,
  }) : isOnline = false,
       isLocalOnly = false,
       _explicitState = DataFreshnessState.offline;

  DataFreshnessState get state {
    final explicit = _explicitState;
    if (explicit != null) return explicit;
    if (isLocalOnly) return DataFreshnessState.local;
    if (!isOnline) return DataFreshnessState.offline;
    if (lastSyncedAt == null) return DataFreshnessState.incomplete;
    final diff = DateTime.now().difference(lastSyncedAt!);
    if (diff.inMinutes >= 15) return DataFreshnessState.stale;
    return DataFreshnessState.live;
  }

  bool get isLive {
    if (isLocalOnly || !isOnline || lastSyncedAt == null) return false;
    if (_explicitState == DataFreshnessState.stale ||
        _explicitState == DataFreshnessState.incomplete) {
      return false;
    }
    final diff = DateTime.now().difference(lastSyncedAt!);
    return diff.inSeconds < 60;
  }

  String get label {
    switch (state) {
      case DataFreshnessState.local:
        return 'بيانات محلية';
      case DataFreshnessState.offline:
        if (lastSyncedAt != null) {
          return 'غير متصل • آخر مزامنة ${_formatTime(lastSyncedAt!)}';
        }
        return 'الفرع غير متصل';
      case DataFreshnessState.incomplete:
        return incompleteBranchCount > 1
            ? 'بيانات ناقصة ($incompleteBranchCount فروع)'
            : 'بيانات ناقصة';
      case DataFreshnessState.stale:
        if (lastSyncedAt != null) {
          return 'متأخر • آخر مزامنة ${_formatTime(lastSyncedAt!)}';
        }
        return 'بيانات غير حديثة';
      case DataFreshnessState.live:
        if (lastSyncedAt == null) return 'لم تتم المزامنة بعد';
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
  }

  static String _formatTime(DateTime dt) {
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final period = dt.hour >= 12 ? 'م' : 'ص';
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute $period';
  }
}
