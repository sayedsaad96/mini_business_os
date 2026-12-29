import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/time/business_time_zone.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../data/services/payment_allocator.dart';
import '../models/party_transaction.dart';

typedef _Row = Map<String, dynamic>;
typedef CollectionPayment = ({String id, DateTime date, int amountMinor});
String _hash(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();
String _date(DateTime d) => d.toIso8601String().split('T').first;
DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
DateTime? _parse(Object? value) =>
    value is String ? DateTime.parse('${value}T00:00:00Z') : null;

String _number(String? phone) {
  var value = (phone ?? '')
      .replaceAllMapped(
        RegExp('[٠-٩۰-۹]'),
        (m) => (m[0]!.codeUnitAt(0) % 16).toString(),
      )
      .replaceAll(RegExp(r'[\s()+.-]'), '');
  if (value.startsWith('00')) {
    value = value.substring(2);
  }
  if (value.startsWith('01') && value.length == 11) {
    value = '2$value';
  }
  return RegExp(r'^[0-9]{7,15}$').hasMatch(value) ? value : '';
}

class FollowUp {
  const FollowUp._({
    required this.key,
    required this.customerId,
    required this.customerName,
    required this.invoiceId,
    required this.invoiceNumber,
    required this.installmentId,
    required this.currency,
    required this.assigneeId,
    required this.phone,
    required this.today,
    required this.dueDate,
    required this.nextContact,
    required this.promisedFor,
    required this.balanceMinor,
    required this.customerBalanceMinor,
    required this.remainingMinor,
    required this.promiseMinor,
    required this.disputed,
    required this.consented,
    required this.sharedPhone,
    required this.needsReview,
    required this.canManage,
    required this.canExport,
    required this.prepared,
    required this.suggestCreditReview,
    required this.revision,
    required this.zone,
  });
  final String key,
      customerId,
      customerName,
      invoiceId,
      invoiceNumber,
      currency,
      assigneeId,
      revision,
      zone;
  final String? phone, installmentId;
  final DateTime today, dueDate, nextContact;
  final DateTime? promisedFor;
  final int balanceMinor, customerBalanceMinor, remainingMinor;
  final int? promiseMinor;
  final bool disputed,
      consented,
      sharedPhone,
      needsReview,
      canManage,
      canExport,
      prepared,
      suggestCreditReview;
  int get overdueDays => math.max(0, today.difference(dueDate).inDays);
  bool get missedPromise =>
      promisedFor != null && promisedFor!.isBefore(today) && remainingMinor > 0;
  bool get canSend =>
      !disputed &&
      !needsReview &&
      !sharedPhone &&
      consented &&
      canExport &&
      canManage &&
      !prepared &&
      remainingMinor > 0 &&
      _number(phone).isNotEmpty;
  String get reminderKey => _hash([key, _date(nextContact), 'manual']);
}

class ReminderPreview {
  const ReminderPreview._(
    this.debt,
    this.merchantName,
    this.asOf,
    this.payments,
    this._scope,
  );
  final FollowUp debt;
  final String merchantName;
  final DateTime asOf;
  final List<CollectionPayment> payments;
  final CommercialScope _scope;
}

/// Reads the same open invoice and installment balances as the receipt form.
/// None of these actions post a receipt, change a credit limit or update a sale.
class CollectionFollowup {
  const CollectionFollowup(this.scope);
  final CommercialScope scope;
  static const _feature = ValueFeature.collections;
  Future<void> _access() async {
    await scope.require(_feature, AppCapability.viewReports);
    await scope.require(_feature, AppCapability.viewParties);
    await scope.require(_feature, AppCapability.recordReceipt);
  }

  Future<void> _export() async {
    await _access();
    await scope.require(_feature, AppCapability.manageParties);
    await scope.require(_feature, AppCapability.exportReports);
  }

  Future<Map<String, String>> assignees() async {
    await _access();
    final rows = await scope.db
        .customSelect(
          """
      SELECT u.id,u.name FROM users u WHERE u.merchant_id=? AND u.is_active=1 AND u.disabled_at IS NULL
      AND u.role IN ('owner','accountant','manager') AND
      (EXISTS(SELECT 1 FROM user_branch_memberships x WHERE x.user_id=u.id AND x.merchant_id=u.merchant_id AND x.branch_id=?)
      OR (u.branch_id=? AND NOT EXISTS(SELECT 1 FROM user_branch_memberships x WHERE x.user_id=u.id AND x.merchant_id=u.merchant_id)))
      ORDER BY u.name
    """,
          variables: [
            Variable(scope.merchantId),
            Variable(scope.branchId),
            Variable(scope.branchId),
          ],
        )
        .get();
    return {
      for (final row in rows) row.read<String>('id'): row.read<String>('name'),
    };
  }

  Future<List<FollowUp>> load() async {
    await _access();
    return scope.db.transaction(() => _read());
  }

  Future<List<FollowUp>> _read({String? only}) async {
    final db = scope.db, m = scope.merchantId, b = scope.branchId;
    final branch =
        await (db.select(db.branches)..where(
              (r) =>
                  r.merchantId.equals(m) &
                  r.id.equals(b) &
                  r.status.equals('active'),
            ))
            .getSingleOrNull();
    if (branch == null) {
      return [];
    }
    final zone = branch.businessTimeZone;
    final today = BusinessTimeZone.dateAt(DateTime.now(), zone);
    final manage = await scope.allows(_feature, AppCapability.manageParties);
    final export =
        manage && await scope.allows(_feature, AppCapability.exportReports);
    final owner = await scope.allows(_feature, AppCapability.viewOwnerControl);
    final customers =
        await (db.select(db.customers)..where(
              (r) =>
                  r.merchantId.equals(m) &
                  r.branchId.equals(b) &
                  r.isWalkIn.equals(false) &
                  r.id.isNotValue('cust-general-cash'),
            ))
            .get();
    final numbers = <String, int>{};
    for (final c in customers) {
      numbers.update(_number(c.phone), (n) => n + 1, ifAbsent: () => 1);
    }
    Future<Map<String, _Row>> records(String name) async => {
      for (final row in await scope.rows(name)) (row['id'] as String): row,
    };
    final promises = await records('payment_promises'),
        consents = await records('collection_consent');
    final contacts = await records('collection_contacts');
    final allocator = PaymentAllocator(db);
    final result = <FollowUp>[];
    for (final c in customers) {
      if (!c.isActive ||
          c.currentBalance <= 0 ||
          (only != null && only != c.id)) {
        continue;
      }
      final targets = await allocator.targets((
        merchantId: m,
        branchId: b,
        partyType: PartyType.customer,
        partyId: c.id,
      ));
      final ambiguous =
          targets.fold<int>(0, (sum, t) => sum + t.outstanding.minorUnits) >
          c.currentBalance;
      final number = _number(c.phone);
      final consent = consents[c.id];
      final multiple = (numbers[number] ?? 0) > 1;
      final allowed =
          manage &&
          number.isNotEmpty &&
          consent?['allowed'] == true &&
          consent?['number'] == _hash(number);
      for (final t in targets) {
        final key = _hash([m, b, c.id, t.invoiceId, t.installmentId]);
        final plan = promises[key];
        final due = BusinessTimeZone.dateAt(t.dueDate, zone);
        final promised = _parse(plan?['promised_for']);
        final next = _parse(plan?['next_contact']) ?? promised ?? due;
        final amount = t.outstanding.minorUnits;
        final agreed = plan?['amount_minor'] as int?;
        final baseline = plan?['opening_minor'] as int? ?? amount;
        final remainder = agreed == null
            ? amount
            : math.min<int>(
                amount,
                math.max<int>(0, agreed - math.max<int>(0, baseline - amount)),
              );
        final prepared = contacts.containsKey(
          _hash([key, _date(next), 'manual']),
        );
        final review = t.needsReview || t.isReopenedBalance || ambiguous;
        final disputed = plan?['disputed'] == true;
        result.add(
          FollowUp._(
            key: key,
            customerId: c.id,
            customerName: c.name,
            invoiceId: t.invoiceId,
            invoiceNumber: t.invoiceNumber,
            installmentId: t.installmentId,
            currency: t.outstanding.currency.code,
            assigneeId: plan?['assignee_id'] as String? ?? scope.userId,
            phone: manage ? c.phone : null,
            today: today,
            dueDate: due,
            nextContact: next,
            promisedFor: promised,
            balanceMinor: amount,
            customerBalanceMinor: c.currentBalance,
            remainingMinor: remainder,
            promiseMinor: agreed,
            disputed: disputed,
            consented: allowed,
            sharedPhone: multiple,
            needsReview: review,
            canManage: manage,
            canExport: export,
            prepared: prepared,
            zone: zone,
            suggestCreditReview:
                owner &&
                !disputed &&
                !review &&
                promised != null &&
                promised.isBefore(today) &&
                due.isBefore(today) &&
                remainder > 0,
            revision: _hash([
              key,
              zone,
              c.name,
              c.phone,
              c.currentBalance,
              amount,
              t.invoiceNumber,
              t.outstanding.currency.code,
              _date(today),
              _date(due),
              plan,
              consent,
              prepared,
              multiple,
              review,
            ]),
          ),
        );
      }
    }
    int rank(FollowUp d) => d.missedPromise ? 0 : 1;
    result.sort((a, b) {
      final byPromise = rank(a).compareTo(rank(b));
      if (byPromise != 0) {
        return byPromise;
      }
      final byDays = b.overdueDays.compareTo(a.overdueDays);
      if (byDays != 0) {
        return byDays;
      }
      final byAmount = b.remainingMinor.compareTo(a.remainingMinor);
      return byAmount != 0 ? byAmount : a.key.compareTo(b.key);
    });
    return result;
  }

  Future<FollowUp> _fresh(FollowUp old) async {
    await _access();
    final current = (await _read(only: old.customerId))
        .where((r) => r.key == old.key)
        .firstOrNull;
    if (current == null || current.revision != old.revision) {
      throw StateError('Debt or access changed');
    }
    return current;
  }

  Future<void> _log(FollowUp d, String kind, _Row data, {String? id}) =>
      scope.put('collection_contacts', id ?? const Uuid().v4(), {
        'key': d.key,
        'customer_id': d.customerId,
        'invoice_id': d.invoiceId,
        'invoice_number': d.invoiceNumber,
        'installment_id': d.installmentId,
        'user_id': scope.userId,
        'kind': kind,
        'at': DateTime.now().toUtc().toIso8601String(),
        ...data,
      });
  Future<void> _change(FollowUp old, String kind, _Row fields) =>
      scope.db.transaction(() async {
        final d = await _fresh(old);
        if (fields['assignee_id'] != null &&
            !(await assignees()).containsKey(fields['assignee_id'])) {
          throw StateError('Unknown assignee');
        }
        final previous = await scope.read('payment_promises', d.key);
        if (kind == 'promise' || kind == 'contact') {
          // Drift stores voucher dates at second precision. A receipt already
          // present in this transaction must never count as a later result.
          fields['prior_receipts'] = [
            for (final receipt in await payments(d)) receipt.id,
          ];
        }
        final event = const Uuid().v4();
        await scope.put('payment_promises', d.key, {
          ...?previous,
          'customer_id': d.customerId,
          'invoice_id': d.invoiceId,
          'installment_id': d.installmentId,
          'user_id': scope.userId,
          'event': event,
          ...fields,
        });
        await _log(d, kind, fields, id: event);
      });
  Future<void> promise(
    FollowUp row, {
    required int amountMinor,
    required DateTime promisedFor,
    required DateTime nextContact,
    required String assigneeId,
  }) {
    if (amountMinor <= 0 ||
        amountMinor > row.balanceMinor ||
        _day(promisedFor).isBefore(row.today) ||
        _day(nextContact).isBefore(row.today) ||
        row.disputed ||
        row.needsReview) {
      throw ArgumentError('Invalid promise');
    }
    return _change(row, 'promise', {
      'amount_minor': amountMinor,
      'opening_minor': row.balanceMinor,
      'promised_for': _date(promisedFor),
      'next_contact': _date(nextContact),
      'assignee_id': assigneeId,
      'due_date': _date(row.dueDate),
      'currency': row.currency,
    });
  }

  Future<void> contact(
    FollowUp row, {
    required String note,
    required DateTime nextContact,
    required String assigneeId,
  }) {
    if (note.trim().isEmpty ||
        note.length > 300 ||
        _day(nextContact).isBefore(row.today)) {
      throw ArgumentError('Invalid follow-up');
    }
    return _change(row, 'contact', {
      'note': note.trim(),
      'next_contact': _date(nextContact),
      'assignee_id': assigneeId,
    });
  }

  Future<void> dispute(FollowUp row, bool disputed) =>
      _change(row, disputed ? 'dispute' : 'resolve', {'disputed': disputed});
  Future<void> consent(FollowUp old, bool allowed) =>
      scope.db.transaction(() async {
        await scope.require(_feature, AppCapability.manageParties);
        final d = await _fresh(old);
        final number = _number(d.phone);
        if (allowed && (number.isEmpty || d.sharedPhone)) {
          throw StateError('Ambiguous phone');
        }
        await scope.put('collection_consent', d.customerId, {
          'allowed': allowed,
          'number': _hash(number),
          'at': DateTime.now().toUtc().toIso8601String(),
          'actor': scope.userId,
        });
        await _log(d, allowed ? 'opt_in' : 'opt_out', {});
      });

  Future<List<Map<String, dynamic>>> history({FollowUp? target}) async {
    await _access();
    final manage = await scope.allows(_feature, AppCapability.manageParties);
    final rows = await scope.rows('collection_contacts');
    final result = <_Row>[];
    for (final row in rows) {
      if (target != null && row['key'] != target.key) {
        continue;
      }
      if (!manage) {
        row.remove('note');
      }
      result.add(row);
    }
    return result
      ..sort((a, b) => (b['at'] as String).compareTo(a['at'] as String));
  }

  // Only signed allocations tied to actual money movements count. A return
  // can reduce the follow-up balance but never becomes a collected payment.
  Future<List<_Row>> _receipts({String? customerId}) async {
    final rows = await scope.db
        .customSelect(
          """
    SELECT a.invoice_id,a.installment_id,a.party_id,a.payment_id,a.signed_amount,m.effective_at
    FROM payment_allocations a JOIN party_transactions t ON t.id=a.payment_id
      AND t.merchant_id=a.merchant_id AND t.branch_id=a.branch_id AND t.party_id=a.party_id AND t.party_type=a.party_type
    JOIN money_account_movements m ON m.transaction_id=t.id AND m.merchant_id=a.merchant_id AND m.branch_id=a.branch_id
      AND m.currency=a.currency AND m.kind IN ('customer_receipt','cheque_clearance')
    JOIN merchants b ON b.id=a.merchant_id AND b.currency=m.currency
    JOIN sales s ON s.id=a.invoice_id AND s.merchant_id=a.merchant_id AND s.branch_id=a.branch_id AND s.customer_id=a.party_id
    WHERE a.merchant_id=? AND a.branch_id=? AND a.party_type='customer'
      AND t.direction='credit' AND t.transaction_type IN ('payment_collection','paymentCollection')
      AND a.signed_amount>0 AND m.signed_amount=t.amount AND s.status<>'cancelled'
      AND NOT EXISTS(SELECT 1 FROM payment_allocations r WHERE r.reverses_allocation_id=a.id)
      AND m.effective_at<=? ${customerId == null ? '' : 'AND a.party_id=?'}
    ORDER BY m.effective_at,a.id
    """,
          variables: [
            Variable(scope.merchantId),
            Variable(scope.branchId),
            Variable(DateTime.now()),
            if (customerId != null) Variable(customerId),
          ],
        )
        .get();
    return rows.map((r) => r.data).toList();
  }

  bool _matches(
    _Row receipt,
    String customer,
    String invoice,
    String? installment,
  ) =>
      receipt['party_id'] == customer &&
      receipt['invoice_id'] == invoice &&
      receipt['installment_id'] == installment;
  DateTime _time(_Row r) => DateTime.fromMillisecondsSinceEpoch(
    (r['effective_at'] as int) * 1000,
    isUtc: true,
  );
  Future<List<CollectionPayment>> payments(FollowUp d) async {
    await _access();
    return [
      for (final r in await _receipts(customerId: d.customerId))
        if (_matches(r, d.customerId, d.invoiceId, d.installmentId))
          (
            id: r['payment_id'] as String,
            date: _time(r),
            amountMinor: r['signed_amount'] as int,
          ),
    ];
  }

  Future<ReminderPreview> preview(FollowUp old) =>
      scope.db.transaction(() async {
        await _export();
        final d = await _fresh(old);
        if (!d.canSend) {
          throw StateError('Reminder unavailable');
        }
        final db = scope.db;
        final m = await (db.select(
          db.merchants,
        )..where((r) => r.id.equals(scope.merchantId))).getSingle();
        return ReminderPreview._(
          d,
          m.businessName,
          DateTime.now().toUtc(),
          List.unmodifiable(await payments(d)),
          scope,
        );
      });

  Future<void> authorizeShare(ReminderPreview prior) =>
      scope.db.transaction(() async {
        if (!identical(prior._scope, scope)) {
          throw StateError('Different scope');
        }
        final current = await preview(prior.debt);
        if (current.merchantName != prior.merchantName ||
            current.payments.length != prior.payments.length ||
            !current.payments.indexed.every(
              (entry) => entry.$2 == prior.payments[entry.$1],
            )) {
          throw StateError('Statement changed');
        }
        final d = current.debt;
        await _export();
        if (await scope.read('collection_contacts', d.reminderKey) != null) {
          throw StateError('Already prepared');
        }
        await _log(d, 'prepared', {
          'channel': 'manual',
          'next_contact': _date(d.nextContact),
          'amount_minor': d.remainingMinor,
        }, id: d.reminderKey);
      });

  /// Every posted allocation is counted at most once, against the most recent
  /// preceding contact on the exact invoice/installment within seven days.
  Future<
    ({
      int linkedMinor,
      int onTime,
      int promises,
      Map<String, List<CollectionPayment>> receipts,
    })
  >
  outcomes() async {
    await _access();
    final events = (await history())
        .where((r) => ['promise', 'contact'].contains(r['kind']))
        .toList();
    final byEvent = <String, List<CollectionPayment>>{};
    final paid = <String, int>{};
    final db = scope.db;
    final zone =
        (await (db.select(db.branches)..where(
                  (b) =>
                      b.id.equals(scope.branchId) &
                      b.merchantId.equals(scope.merchantId),
                ))
                .getSingle())
            .businessTimeZone;
    int total = 0;
    for (final r in await _receipts()) {
      final at = _time(r);
      bool credited = false;
      for (final e in events) {
        if (!_matches(
          r,
          e['customer_id'] as String,
          e['invoice_id'] as String,
          e['installment_id'] as String?,
        )) {
          continue;
        }
        final start = DateTime.parse(e['at'] as String);
        if ((e['prior_receipts'] as List?)?.contains(r['payment_id']) == true) {
          continue;
        }
        if (start.millisecondsSinceEpoch ~/ 1000 >
            at.millisecondsSinceEpoch ~/ 1000) {
          continue;
        }
        final amount = r['signed_amount'] as int;
        final id = e['id'] as String;
        if (!credited && at.isBefore(start.add(const Duration(days: 7)))) {
          byEvent.putIfAbsent(id, () => []).add((
            id: r['payment_id'] as String,
            date: at,
            amountMinor: amount,
          ));
          total += amount;
          credited = true;
        }
        if (e['kind'] == 'promise') {
          if (!BusinessTimeZone.dateAt(
            at,
            zone,
          ).isAfter(_parse(e['promised_for'])!)) {
            paid[id] = (paid[id] ?? 0) + amount;
          }
          break;
        }
      }
    }
    final promises = events.where(
      (e) =>
          e['kind'] == 'promise' &&
          !_parse(e['promised_for'])!
              .isAfter(BusinessTimeZone.dateAt(DateTime.now(), zone)),
    );
    return (
      linkedMinor: total,
      onTime: promises
          .where((e) => (paid[e['id']] ?? 0) >= (e['amount_minor'] as int))
          .length,
      promises: promises.length,
      receipts: byEvent,
    );
  }
}
