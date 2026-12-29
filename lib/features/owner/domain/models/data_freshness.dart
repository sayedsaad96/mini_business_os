import '../../../../core/l10n/app_locale_state.dart';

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

  String get label => localizedLabel(AppLocaleState.isEnglish);

  String localizedLabel(bool isEnglish) {
    switch (state) {
      case DataFreshnessState.local:
        return isEnglish ? 'Local data' : 'بيانات محلية';
      case DataFreshnessState.offline:
        if (lastSyncedAt != null) {
          final time = formatLocalizedTime(lastSyncedAt!, isEnglish: isEnglish);
          return isEnglish
              ? 'Offline • Last synced $time'
              : 'غير متصل • آخر مزامنة $time';
        }
        return isEnglish ? 'Branch offline' : 'الفرع غير متصل';
      case DataFreshnessState.incomplete:
        if (isEnglish) {
          return incompleteBranchCount > 1
              ? 'Incomplete data ($incompleteBranchCount branches)'
              : 'Incomplete data';
        }
        return incompleteBranchCount > 1
            ? 'بيانات ناقصة ($incompleteBranchCount فروع)'
            : 'بيانات ناقصة';
      case DataFreshnessState.stale:
        if (lastSyncedAt != null) {
          final time = formatLocalizedTime(lastSyncedAt!, isEnglish: isEnglish);
          return isEnglish
              ? 'Delayed • Last synced $time'
              : 'متأخر • آخر مزامنة $time';
        }
        return isEnglish ? 'Stale data' : 'بيانات غير حديثة';
      case DataFreshnessState.live:
        if (lastSyncedAt == null) {
          return isEnglish ? 'Not synced yet' : 'لم تتم المزامنة بعد';
        }
        final diff = DateTime.now().difference(lastSyncedAt!);
        if (diff.inSeconds < 60) {
          return isEnglish ? 'Updated now' : 'محدث الآن';
        } else if (diff.inMinutes < 60) {
          final mins = diff.inMinutes;
          if (isEnglish) {
            return mins == 1 ? '1 min ago' : '$mins mins ago';
          }
          if (mins == 1) return 'منذ دقيقة واحدة';
          if (mins == 2) return 'منذ دقيقتين';
          if (mins >= 3 && mins <= 10) return 'منذ $mins دقائق';
          return 'منذ $mins دقيقة';
        } else {
          final time = formatLocalizedTime(lastSyncedAt!, isEnglish: isEnglish);
          return isEnglish ? 'Last synced $time' : 'آخر مزامنة $time';
        }
    }
  }
}
