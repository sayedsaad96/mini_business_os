import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../models/data_freshness.dart';
import '../repositories/owner_remote_repository.dart';

enum DigestField { sales, collections, expenses, cashVariance, profit }

class DigestBranch {
  const DigestBranch({
    required this.id,
    required this.name,
    required this.businessDay,
    required this.timeZone,
    required this.sourceAt,
    required this.fresh,
    required this.sales,
    required this.collections,
    required this.expenses,
    required this.cashVariance,
    this.profit,
    this.local = false,
  });
  final String id, name, timeZone;
  final DateTime? businessDay, sourceAt;
  final bool fresh, local;
  final int? sales, collections, expenses, cashVariance, profit;

  int? value(DigestField field) => switch (field) {
    DigestField.sales => sales,
    DigestField.collections => collections,
    DigestField.expenses => expenses,
    DigestField.cashVariance => cashVariance,
    DigestField.profit => profit,
  };

  bool confirmed(DateTime asOf) {
    if (!fresh || businessDay == null || !BusinessTimeZone.isKnown(timeZone)) {
      return false;
    }
    if (!local && (sourceAt == null || sourceAt!.isAfter(asOf))) {
      return false;
    }
    final today = BusinessTimeZone.dateAt(asOf, timeZone);
    return businessDay!.year == today.year &&
        businessDay!.month == today.month &&
        businessDay!.day == today.day;
  }

  Map<String, dynamic> toJson() => {
    'branch_id': id,
    'branch_name': name,
    'business_day': businessDay?.toIso8601String(),
    'time_zone': timeZone,
    'source_at': sourceAt?.toUtc().toIso8601String(),
    'fresh': fresh,
    'local': local,
    'sales': sales,
    'collections': collections,
    'expenses': expenses,
    'cash_variance': cashVariance,
    'profit': profit,
  };

  factory DigestBranch.fromJson(
    Map<String, dynamic> json, {
    bool offline = false,
  }) => DigestBranch(
    id: json['branch_id'] as String,
    name: json['branch_name'] as String,
    businessDay: DateTime.tryParse(json['business_day'] as String? ?? ''),
    timeZone: json['time_zone'] as String,
    sourceAt: DateTime.tryParse(json['source_at'] as String? ?? ''),
    fresh: offline ? false : json['fresh'] == true,
    local: !offline && json['local'] == true,
    sales: json['sales'] as int?,
    collections: json['collections'] as int?,
    expenses: json['expenses'] as int?,
    cashVariance: json['cash_variance'] as int?,
    profit: json['profit'] as int?,
  );
}

class DailyDigest {
  DailyDigest({
    required this.asOf,
    required List<DigestBranch> branches,
    this.offline = false,
  }) : branches = List.unmodifiable(branches);
  final DateTime asOf;
  final bool offline;
  final List<DigestBranch> branches;
  Iterable<DigestBranch> get confirmed =>
      branches.where((b) => b.confirmed(asOf));
  Iterable<DigestBranch> get delayed =>
      branches.where((b) => !b.confirmed(asOf));
  bool get complete =>
      branches.isNotEmpty &&
      delayed.isEmpty &&
      confirmed.every(
        (b) => [
          b.sales,
          b.collections,
          b.expenses,
          b.cashVariance,
        ].every((n) => n != null),
      );

  int? total(DigestField field) {
    final rows = confirmed.toList();
    if (rows.isEmpty || rows.any((b) => b.value(field) == null)) {
      return null;
    }
    return rows.fold<int>(0, (sum, b) => sum + b.value(field)!);
  }

  String get contentKey => sha256
      .convert(
        utf8.encode(
          jsonEncode({
            'branches': [
              for (final b in branches)
                {...b.toJson(), 'confirmed': b.confirmed(asOf)},
            ],
          }),
        ),
      )
      .toString();
}

DailyDigest buildDailyDigest({
  required DateTime asOf,
  required List<DigestBranch> branches,
  bool offline = false,
}) {
  final seen = <String>{};
  if (branches.any((b) => b.id.isEmpty || !seen.add(b.id))) {
    throw ArgumentError('Duplicate branch');
  }
  final ordered = List<DigestBranch>.of(branches)
    ..sort((a, b) => a.id.compareTo(b.id));
  return DailyDigest(asOf: asOf.toUtc(), branches: ordered, offline: offline);
}

int nextDigestVersion(String key, List<Map<String, dynamic>> records) {
  final ordered = List<Map<String, dynamic>>.of(records)
    ..sort(
      (a, b) =>
          (a['version'] as int? ?? 0).compareTo(b['version'] as int? ?? 0),
    );
  if (ordered.isNotEmpty && ordered.last['content_key'] == key) {
    return ordered.last['version'] as int;
  }
  return (ordered.isEmpty ? 0 : ordered.last['version'] as int) + 1;
}

class DailyDigestService {
  DailyDigestService(this.scope);
  final CommercialScope scope;
  Future<void> _view() async {
    await scope.require(
      ValueFeature.ownerDigest,
      AppCapability.viewOwnerControl,
    );
    await scope.require(ValueFeature.ownerDigest, AppCapability.viewReports);
  }

  Future<void> _export() async {
    await _view();
    await scope.require(ValueFeature.ownerDigest, AppCapability.exportReports);
  }

  Future<bool> _profitAllowed() async {
    try {
      await scope.require(
        ValueFeature.ownerDigest,
        AppCapability.viewProfitReports,
      );
      return true;
    } on StateError {
      return false;
    }
  }

  Future<DailyDigest> load({DateTime? asOf}) async {
    await _view();
    final moment = (asOf ?? DateTime.now()).toUtc();
    final profitAllowed = await _profitAllowed();
    try {
      final metrics = await getIt<OwnerRemoteRepository>().getPulseMetrics(
        scope.merchantId,
        branchId: scope.isPairedOwner ? null : scope.branchId,
      );
      await _view();
      final branches = metrics.branchSummaries.where(
        (b) => scope.isPairedOwner || b.branchId == scope.branchId,
      );
      final digest = buildDailyDigest(
        asOf: moment,
        branches: [
          for (final b in branches)
            DigestBranch(
              id: b.branchId,
              name: b.branchName,
              businessDay: b.businessDate,
              timeZone: b.businessTimeZone,
              sourceAt: b.lastSyncAt,
              local: b.freshness.state == DataFreshnessState.local,
              fresh:
                  b.freshness.state == DataFreshnessState.live ||
                  b.freshness.state == DataFreshnessState.local,
              sales: b.freshness.state == DataFreshnessState.incomplete
                  ? null
                  : b.salesToday,
              collections: b.collectionsToday,
              expenses: b.expensesToday,
              cashVariance: b.cashVarianceToday,
              profit: profitAllowed ? b.profitToday : null,
            ),
        ],
      );
      if (scope.isPairedOwner) {
        await scope.put('digest_access', scope.userId, {
          'user_id': scope.userId,
          'branch_ids': digest.branches.map((b) => b.id).toList(),
          'branches': [for (final branch in digest.branches) branch.toJson()],
        });
      }
      return digest;
    } catch (error) {
      // A remote offline view uses only the last server-authorized branch set.
      // The saved figures are explicitly marked stale and cannot be shared.
      if (!scope.isPairedOwner ||
          (error is! SocketException && error is! TimeoutException)) {
        rethrow;
      }
      await _view();
      final access = await scope.read('digest_access', scope.userId);
      if (access == null || access['user_id'] != scope.userId) {
        rethrow;
      }
      final allowed = (access['branch_ids'] as List)
          .whereType<String>()
          .toSet();
      if (access['branches'] is! List) rethrow;
      final branches = <DigestBranch>[];
      for (final raw in access['branches'] as List) {
        final data = Map<String, dynamic>.from(raw as Map);
        if (allowed.contains(data['branch_id'])) {
          if (!profitAllowed) {
            data['profit'] = null;
          }
          branches.add(DigestBranch.fromJson(data, offline: true));
        }
      }
      return buildDailyDigest(asOf: moment, branches: branches, offline: true);
    }
  }

  Future<List<Map<String, dynamic>>> history() async {
    await _view();
    final rows = await scope.rows('daily_digests');
    final current = await load();
    final accessible = current.branches.map((b) => b.id).toSet();
    final profitAllowed = await _profitAllowed();
    return [
      for (final row in rows)
        if ((row['branches'] as List).every(
          (b) => accessible.contains(b['branch_id']),
        ))
          {
            ...row,
            'branches': [
              for (final value in row['branches'] as List)
                {
                  ...value as Map<String, dynamic>,
                  if (!profitAllowed) 'profit': null,
                },
            ],
          },
    ];
  }

  Future<Map<String, dynamic>> prepare(
    DailyDigest selected, {
    required Set<DigestField> fields,
    required bool english,
    List<String> actions = const [],
  }) async {
    await _export();
    if (fields.isEmpty) {
      throw ArgumentError('Select a field');
    }
    if (fields.contains(DigestField.profit)) {
      await scope.require(
        ValueFeature.ownerDigest,
        AppCapability.viewProfitReports,
      );
    }
    if (selected.offline || selected.branches.isEmpty) {
      throw StateError('Online branch selection required');
    }
    final fresh = await load();
    if (fresh.offline) {
      throw StateError('Offline');
    }
    final byId = {for (final b in fresh.branches) b.id: b};
    if (selected.branches.any((b) => !byId.containsKey(b.id))) {
      throw StateError('Branch access changed');
    }
    final latest = buildDailyDigest(
      asOf: fresh.asOf,
      branches: [for (final b in selected.branches) byId[b.id]!],
    );
    if (latest.contentKey != selected.contentKey) {
      throw StateError('Digest changed');
    }
    return scope.db.transaction(() async {
      await _export();
      if (fields.contains(DigestField.profit)) {
        await scope.require(
          ValueFeature.ownerDigest,
          AppCapability.viewProfitReports,
        );
      }
      final rows = await scope.rows('daily_digests');
      final dates =
          latest.branches
              .map(
                (b) => BusinessTimeZone.isKnown(b.timeZone)
                    ? BusinessTimeZone.dateAt(
                        latest.asOf,
                        b.timeZone,
                      ).toIso8601String().split('T').first
                    : 'unknown',
              )
              .toSet()
              .toList()
            ..sort();
      final group =
          '${dates.join(',')}|${latest.branches.map((b) => b.id).join(',')}';
      final earlier = rows.where((r) => r['group'] == group).toList();
      final chosen = [
        for (final f in DigestField.values)
          if (fields.contains(f)) f.name,
      ];
      final cleanActions = [
        for (final action in actions.take(3))
          if (action.trim().isNotEmpty && action.length <= 150)
            action.replaceAll(RegExp(r'[\r\n\t]'), ' ').trim(),
      ];
      final key = sha256
          .convert(
            utf8.encode(
              jsonEncode({
                'data': latest.contentKey,
                'fields': chosen,
                'english': english,
                'actions': cleanActions,
              }),
            ),
          )
          .toString();
      final version = nextDigestVersion(key, earlier);
      final id = sha256.convert(utf8.encode('$group|$version')).toString();
      final old = await scope.read('daily_digests', id);
      if (old != null) {
        return old;
      }
      final record = <String, dynamic>{
        'group': group,
        'version': version,
        'content_key': key,
        'created_at': latest.asOf.toIso8601String(),
        'actor_id': scope.userId,
        'branches': [for (final b in latest.branches) b.toJson()],
        'fields': chosen,
        'english': english,
        'actions': cleanActions,
      };
      await scope.put('daily_digests', id, record);
      return {...record, 'id': id};
    });
  }

  Future<void> verifyForShare(DailyDigest selected) async {
    await _export();
    final current = await load();
    if (selected.offline || current.offline) {
      throw StateError('Offline');
    }
    final byId = {for (final b in current.branches) b.id: b};
    if (selected.branches.any((b) => !byId.containsKey(b.id))) {
      throw StateError('Branch access changed');
    }
    final latest = buildDailyDigest(
      asOf: current.asOf,
      branches: [for (final b in selected.branches) byId[b.id]!],
    );
    if (latest.contentKey != selected.contentKey) {
      throw StateError('Digest changed');
    }
    await _export();
  }
}
