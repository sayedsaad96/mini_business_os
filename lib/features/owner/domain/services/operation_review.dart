import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../sync/domain/models/device_sync_status.dart';

typedef ReviewData = Map<String, dynamic>;

const reviewRuleKeys = [
  'returns',
  'variance',
  'discount',
  'cancellation',
  'below_cost',
  'adjustment',
  'outside_hours',
];

class ShiftFacts {
  const ShiftFacts({
    required this.id,
    required this.start,
    required this.end,
    required this.invoices,
    required this.returns,
    required this.returnIds,
    required this.variance,
    required this.valid,
  });
  final String id;
  final DateTime start, end;
  final int invoices, returns;
  final List<String> returnIds;
  final int? variance;
  final bool valid;
}

class ReviewAlert {
  const ReviewAlert({
    required this.id,
    required this.rule,
    required this.shiftId,
    required this.start,
    required this.end,
    required this.evidence,
    required this.numerator,
    required this.denominator,
    this.baselineNumerator = 0,
    this.baselineDenominator = 0,
    this.insufficient = false,
    this.status = 'new',
    this.reason = '',
    this.history = const [],
    this.archived = false,
    this.createdAt,
    this.threshold,
    this.referenceStart,
    this.referenceEnd,
  });
  final String id, rule, shiftId, status, reason;
  final List<String> evidence;
  final List<ReviewData> history;
  final int numerator, denominator, baselineNumerator, baselineDenominator;
  final int? threshold;
  final DateTime start, end;
  final DateTime? createdAt;
  final DateTime? referenceStart, referenceEnd;
  final bool insufficient, archived;
  bool get isOpen =>
      !insufficient && !archived && (status == 'new' || status == 'in_review');

  ReviewData toRecord() => {
    'rule': rule,
    'shift_id': shiftId,
    'start': start.toUtc().toIso8601String(),
    'end': end.toUtc().toIso8601String(),
    'ref_start': referenceStart?.toUtc().toIso8601String(),
    'ref_end': referenceEnd?.toUtc().toIso8601String(),
    'numerator': numerator,
    'denominator': denominator,
    'baseline_n': baselineNumerator,
    'baseline_d': baselineDenominator,
    'evidence': evidence,
    'threshold': threshold,
    'status': status,
    'reason': reason,
    'history': history,
  };
  factory ReviewAlert.saved(
    ReviewData row,
    String zone, {
    bool archived = false,
  }) {
    DateTime date(String key) =>
        BusinessTimeZone.localTime(DateTime.parse(row[key] as String), zone);
    return ReviewAlert(
      id: row['id'] as String,
      rule: row['rule'] as String,
      shiftId: row['shift_id'] as String,
      status: row['status'] as String,
      reason: row['reason'] as String,
      start: date('start'),
      end: date('end'),
      createdAt: date('created_at'),
      archived: archived,
      referenceStart: row['ref_start'] == null ? null : date('ref_start'),
      referenceEnd: row['ref_end'] == null ? null : date('ref_end'),
      evidence: List<String>.from(row['evidence'] as List),
      history: List<ReviewData>.from(row['history'] as List),
      numerator: row['numerator'] as int,
      denominator: row['denominator'] as int,
      threshold: row['threshold'] as int?,
      baselineNumerator: row['baseline_n'] as int,
      baselineDenominator: row['baseline_d'] as int,
    );
  }
}

/// Use pooled counts, never an unweighted average of differently sized shifts.
List<ReviewAlert> evaluateShift(
  ShiftFacts shift,
  List<ShiftFacts> history, {
  required String branchId,
  int? varianceThreshold,
  bool returnsEnabled = true,
  bool varianceEnabled = true,
}) {
  final duration = shift.end.difference(shift.start).inMinutes;
  final comparable = history.where((s) {
    final length = s.end.difference(s.start).inMinutes;
    final gap = (s.start.hour - shift.start.hour).abs();
    return s.valid &&
        !s.end.isAfter(shift.start) &&
        s.start.weekday == shift.start.weekday &&
        (gap <= 2 || gap >= 22) &&
        length * 2 >= duration &&
        length <= duration * 2;
  }).toList()..sort((a, b) => a.start.compareTo(b.start));
  final reference = comparable.where((s) => s.invoices > 0).toList();
  final baseReturns = reference.fold<int>(0, (n, s) => n + s.returns);
  final baseInvoices = reference.fold<int>(0, (n, s) => n + s.invoices);
  final result = <ReviewAlert>[];
  if (returnsEnabled) {
    final insufficient =
        !shift.valid ||
        shift.invoices < 30 ||
        reference.length < 10 ||
        baseInvoices == 0;
    if (insufficient ||
        (shift.returns * 100 > 5 * shift.invoices &&
            shift.returns * baseInvoices > 3 * baseReturns * shift.invoices)) {
      result.add(
        ReviewAlert(
          id: 'returns:$branchId:${shift.id}:v1',
          rule: 'returns',
          shiftId: shift.id,
          start: shift.start,
          end: shift.end,
          evidence: shift.returnIds,
          numerator: shift.returns,
          denominator: shift.invoices,
          baselineNumerator: baseReturns,
          baselineDenominator: baseInvoices,
          referenceStart: reference.firstOrNull?.start,
          referenceEnd: reference.lastOrNull?.end,
          insufficient: insufficient,
        ),
      );
    }
  }
  if (varianceEnabled &&
      varianceThreshold != null &&
      varianceThreshold > 0 &&
      shift.valid &&
      shift.variance != null &&
      shift.variance!.abs() >= varianceThreshold) {
    final prior = comparable
        .where(
          (s) => s.variance != null && s.variance!.abs() >= varianceThreshold,
        )
        .toList();
    if (prior.isNotEmpty) {
      result.add(
        ReviewAlert(
          id: 'variance:$branchId:${shift.id}:v1',
          rule: 'variance',
          shiftId: shift.id,
          start: shift.start,
          end: shift.end,
          evidence: [shift.id, ...prior.map((s) => s.id)],
          numerator: shift.variance!,
          denominator: varianceThreshold,
          baselineNumerator: prior.length,
          baselineDenominator: comparable.length,
          threshold: varianceThreshold,
          referenceStart: comparable.first.start,
          referenceEnd: comparable.last.end,
        ),
      );
    }
  }
  return result;
}

class OperationReviewService {
  const OperationReviewService(this.scope);
  final CommercialScope scope;
  static const feature = ValueFeature.reviewAlerts;

  Future<void> _authorize() async {
    await scope.require(feature, AppCapability.viewOwnerControl);
    await scope.require(feature, AppCapability.viewAuditLogs);
    await scope.require(feature, AppCapability.viewReports);
    await scope.require(feature, AppCapability.viewProfitReports);
  }

  Future<Map<String, ReviewData>> rules() async {
    await _authorize();
    final rows = await scope.rows('review_rules');
    return {
      for (final key in reviewRuleKeys)
        key:
            rows.where((r) => r['id'] == key).firstOrNull ??
            {
              'enabled': [
                'returns',
                'cancellation',
                'below_cost',
              ].contains(key),
            },
    };
  }

  Future<void> setRule(
    String id, {
    required bool enabled,
    int? threshold,
    int? startHour,
    int? endHour,
  }) async {
    await _authorize();
    await scope.require(feature, AppCapability.managePolicies);
    if (!reviewRuleKeys.contains(id) ||
        (enabled &&
            ['variance', 'discount', 'adjustment'].contains(id) &&
            (threshold == null || threshold <= 0)) ||
        (enabled &&
            id == 'outside_hours' &&
            (startHour == null ||
                endHour == null ||
                startHour == endHour ||
                startHour < 0 ||
                startHour > 23 ||
                endHour < 0 ||
                endHour > 23))) {
      throw ArgumentError('Invalid thresholds');
    }
    final old = await scope.read('review_rules', id);
    await scope.put('review_rules', id, {
      ...?old,
      'enabled': enabled,
      'threshold': ?threshold,
      'start': ?startHour,
      'end': ?endHour,
      'user_id': scope.userId,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  // Never attribute unsynced or future activity to a shift in a commercial deployment.
  Future<DateTime?> _cutoff() async {
    final db = scope.db;
    final meta = await (db.select(
      db.syncMeta,
    )..where((r) => r.key.equals('device_status'))).getSingleOrNull();
    final now = DateTime.now().toUtc();
    if (meta == null) {
      return scope.sessionId == null || CommercialScope.pilot ? now : null;
    }
    try {
      final s = DeviceSyncStatus.fromJson(jsonDecode(meta.value) as ReviewData);
      final at = s.lastSyncAt;
      if (!s.isActiveWriter ||
          s.deviceRole != 'writer' ||
          s.branchId != scope.branchId ||
          s.merchantId != scope.merchantId ||
          at == null ||
          at.isAfter(s.serverTime) ||
          at.isAfter(now) ||
          s.serverTime.difference(meta.updatedAt).abs() >
              const Duration(minutes: 5) ||
          meta.updatedAt.isAfter(now.add(const Duration(minutes: 5)))) {
        return null;
      }
      return at;
    } catch (_) {
      return null;
    }
  }

  Future<List<ReviewAlert>> load({bool persist = true}) async {
    await _authorize();
    return scope.db.transaction(() async {
      final db = scope.db, m = scope.merchantId, b = scope.branchId;
      final branch = await (db.select(
        db.branches,
      )..where((r) => r.merchantId.equals(m) & r.id.equals(b))).getSingle();
      final zone = branch.businessTimeZone;
      if (!BusinessTimeZone.isKnown(zone)) {
        throw StateError('Unknown time zone');
      }
      final cutoff = await _cutoff();
      final config = await rules();
      bool enabled(String key) => config[key]?['enabled'] == true;
      int? limit(String key) => config[key]?['threshold'] as int?;
      final saved = {
        for (final r in await scope.rows('operation_reviews'))
          (r['id'] as String): r,
      };
      final shifts =
          await (db.select(db.cashShifts)
                ..where((s) => s.merchantId.equals(m) & s.branchId.equals(b))
                ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
                ..limit(181))
              .get();
      final result = <ReviewAlert>[];
      final evaluated = <String>{};
      final history = <ShiftFacts>[];
      final closed = shifts
          .where((s) => s.status == 'closed' && s.closedAt != null)
          .take(180)
          .toList()
          .reversed
          .toList();
      // Only scan rows in the retained comparison window. The shifted day and
      // weekday use the branch calendar, never the operator computer's zone.
      final floor = closed.firstOrNull?.openedAt ?? DateTime.now();
      Future<List<QueryRow>> query(String sql) => db
          .customSelect(
            '$sql ORDER BY created_at',
            variables: [Variable(m), Variable(b), Variable(floor)],
          )
          .get();
      final sales = await query("""
        SELECT s.id,s.created_at,s.cashier_id,s.discount_amount,
        EXISTS(SELECT 1 FROM sale_items i WHERE i.sale_id=s.id AND i.issued_inventory_value>0
          AND i.line_net_amount IS NOT NULL AND i.line_net_amount*100<i.issued_inventory_value) AS below
        FROM sales s WHERE s.merchant_id=? AND s.branch_id=? AND s.created_at>=? AND s.status IN ('completed','partially_returned','refunded')
      """);
      final returned = await query(
        "SELECT id,created_at FROM returns WHERE merchant_id=? AND branch_id=? AND created_at>=? AND return_type='sale_return'",
      );
      final cancelled = await query("""
        SELECT s.id,s.cancelled_at AS created_at FROM sales s WHERE s.merchant_id=? AND s.branch_id=? AND s.cancelled_at>=?
          AND s.status='cancelled' AND EXISTS(SELECT 1 FROM money_account_movements x WHERE x.merchant_id=s.merchant_id
            AND x.branch_id=s.branch_id AND x.transaction_id=s.id AND x.kind='sale' AND x.signed_amount>0 AND x.effective_at<=s.cancelled_at)
      """);
      final adjustments = await query("""
        SELECT id,created_at FROM stock_movements WHERE merchant_id=? AND branch_id=? AND created_at>=?
        AND movement_type IN ('adjustment_in','adjustment_out') AND quantity_value<>0
      """);
      // Locate each interval by binary search instead of rescanning the
      // branch's entire invoice history for each shift on the home screen.
      int lowerBound(List<QueryRow> events, DateTime at) {
        int lo = 0, hi = events.length;
        while (lo < hi) {
          final mid = (lo + hi) ~/ 2;
          if (events[mid].read<DateTime>('created_at').isBefore(at)) {
            lo = mid + 1;
          } else {
            hi = mid;
          }
        }
        return lo;
      }

      for (final shift in closed) {
        final start = shift.openedAt, end = shift.closedAt!;
        final valid =
            cutoff != null &&
            !end.isAfter(cutoff) &&
            end.isAfter(start) &&
            !shifts.any(
              (s) =>
                  s.id != shift.id &&
                  s.openedAt.isBefore(end) &&
                  (s.closedAt == null || s.closedAt!.isAfter(start)),
            );
        List<QueryRow> within(List<QueryRow> rows) => !valid
            ? []
            : rows.sublist(lowerBound(rows, start), lowerBound(rows, end));

        List<String> ids(Iterable<QueryRow> rows) =>
            rows.map((r) => r.read<String>('id')).toSet().toList()..sort();
        final invoices = within(sales), docs = ids(within(returned));
        final facts = ShiftFacts(
          id: shift.id,
          start: BusinessTimeZone.localTime(start, zone),
          end: BusinessTimeZone.localTime(end, zone),
          invoices: invoices.length,
          returns: docs.length,
          returnIds: docs,
          variance: shift.variance,
          valid: valid,
        );
        final alerts = evaluateShift(
          facts,
          history,
          branchId: b,
          varianceThreshold: limit('variance'),
          returnsEnabled: enabled('returns'),
          varianceEnabled: enabled('variance'),
        );
        history.add(facts);
        void emit(
          String key,
          List<String> evidence, {
          int? denominator,
          int? threshold,
        }) {
          if (!valid || !enabled(key) || evidence.isEmpty) {
            return;
          }
          alerts.add(
            ReviewAlert(
              id: '$key:$b:${shift.id}:v1',
              rule: key,
              shiftId: shift.id,
              start: facts.start,
              end: facts.end,
              numerator: evidence.length,
              denominator: denominator ?? invoices.length,
              evidence: evidence,
              threshold: threshold,
            ),
          );
        }

        final discounts = <String, List<QueryRow>>{};
        if (enabled('discount') && limit('discount') != null) {
          for (final row in invoices) {
            final account = row.readNullable<String>('cashier_id');
            if (account != null &&
                account.isNotEmpty &&
                row.read<int>('discount_amount') >= limit('discount')!) {
              discounts.putIfAbsent(account, () => []).add(row);
            }
          }
          emit(
            'discount',
            ids(discounts.values.where((v) => v.length >= 2).expand((v) => v)),
            threshold: limit('discount'),
          );
        }
        emit(
          'below_cost',
          ids(invoices.where((r) => r.read<int>('below') == 1)),
        );
        emit('cancellation', ids(within(cancelled)), denominator: 0);
        final changes = ids(within(adjustments));
        if (changes.length >= (limit('adjustment') ?? 1)) {
          emit(
            'adjustment',
            changes,
            denominator: 0,
            threshold: limit('adjustment'),
          );
        }
        if (enabled('outside_hours')) {
          final from = config['outside_hours']!['start'] as int,
              to = config['outside_hours']!['end'] as int;
          emit(
            'outside_hours',
            ids(
              invoices.where((r) {
                final h = BusinessTimeZone.localTime(
                  r.read<DateTime>('created_at'),
                  zone,
                ).hour;
                return from < to ? h < from || h >= to : h >= to && h < from;
              }),
            ),
          );
        }
        if (!valid && !enabled('returns') && shift.id == closed.last.id) {
          alerts.add(
            ReviewAlert(
              id: 'clock:$b:${shift.id}',
              rule: 'clock',
              shiftId: shift.id,
              start: facts.start,
              end: facts.end,
              evidence: [],
              numerator: 0,
              denominator: 0,
              insufficient: true,
            ),
          );
        }
        for (final alert in alerts) {
          if (alert.insufficient) {
            if (shift.id == closed.last.id) {
              result.add(alert);
            }
            continue;
          }
          evaluated.add(alert.id);
          final row = saved[alert.id];
          if (row == null && persist) {
            await scope.put('operation_reviews', alert.id, {
              ...alert.toRecord(),
              'created_at': DateTime.now().toUtc().toIso8601String(),
            });
          }
          result.add(row == null ? alert : ReviewAlert.saved(row, zone));
        }
      }
      if (persist) {
        for (final entry in saved.entries) {
          if (!evaluated.contains(entry.key)) {
            result.add(ReviewAlert.saved(entry.value, zone, archived: true));
          }
        }
      }
      await _authorize();
      result.sort((a, b) => b.end.compareTo(a.end));
      return result;
    });
  }

  Future<void> decide(
    String id,
    String status,
    String reason, {
    int? expectedVersion,
  }) async {
    if (!const {'in_review', 'justified', 'needs_action'}.contains(status) ||
        reason.trim().isEmpty ||
        reason.length > 400) {
      throw ArgumentError('A status and reason are required');
    }
    await _authorize();
    await scope.db.transaction(() async {
      final record = await scope.read('operation_reviews', id);
      if (record == null) {
        throw StateError('Review not found');
      }
      final log = List<ReviewData>.from(record['history'] as List);
      if (expectedVersion != null && log.length != expectedVersion) {
        throw StateError('Review changed');
      }
      if (record['status'] == status && record['reason'] == reason.trim()) {
        return;
      }
      final event = {
        'status': status,
        'reason': reason.trim(),
        'by': scope.userId,
        'at': DateTime.now().toUtc().toIso8601String(),
      };
      await _authorize();
      await scope.put('operation_reviews', id, {
        ...record,
        ...event,
        'history': [...log, event],
      });
    });
  }

  /// Resolve the saved IDs only inside the active merchant and branch.
  Future<List<({String label, String details})>> documents(String id) async {
    await _authorize();
    final record = await scope.read('operation_reviews', id);
    if (record == null) {
      throw StateError('Unknown review');
    }
    final ids = (record['evidence'] as List).cast<String>();
    final sql = switch (record['rule']) {
      'returns' => "SELECT id,return_number label,source_invoice_number detail,total_amount value FROM returns",
      'variance' => "SELECT id,CAST(shift_number AS TEXT) label,status detail,variance value FROM cash_shifts",
      'adjustment' => "SELECT id,movement_type label,product_id detail,quantity_value value,quantity_scale FROM stock_movements",
      'discount' => "SELECT id,invoice_number label,status detail,discount_amount value FROM sales",
      _ => "SELECT id,invoice_number label,status detail,total_amount value FROM sales",
    };
    final result = <({String label, String details})>[];
    for (var i = 0; i < ids.length; i += 200) {
      final batch = ids.skip(i).take(200).toList();
      final rows = await scope.db
          .customSelect(
            "$sql WHERE merchant_id=? AND branch_id=? AND id IN (${List.filled(batch.length, '?').join(',')})",
            variables: [
              Variable(scope.merchantId),
              Variable(scope.branchId),
              ...batch.map(Variable.new),
            ],
          )
          .get();
      for (final r in rows) {
        final value = r.readNullable<int>('value');
        final detail = r.readNullable<String>('detail') ?? '';
        result.add((
          label: r.read<String>('label'),
          details:
              '$detail · ${value == null
                  ? '—'
                  : record['rule'] == 'adjustment'
                  ? "$value/${r.read<int>('quantity_scale')}"
                  : "${value < 0 ? '-' : ''}${value.abs() ~/ 100}.${(value.abs() % 100).toString().padLeft(2, '0')}"}',
        ));
      }
    }
    await _authorize();
    return result;
  }
}
