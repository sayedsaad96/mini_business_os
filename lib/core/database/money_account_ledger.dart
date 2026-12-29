import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../l10n/app_locale_state.dart';
import 'app_database.dart';

/// Posts a signed movement and updates the branch account balance atomically.
class MoneyAccountLedger {
  MoneyAccountLedger(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();
  static const chequeClearance = 'cheque_clearance';
  static const chequeReversal = 'cheque_reversal';
  static final _int64Limit = BigInt.one << 63;

  static int checkedMinorUnits(BigInt value) {
    if (value < -_int64Limit || value >= _int64Limit) {
      throw RangeError(
        l10n(
          'المبلغ يتجاوز الحد المدعوم للحساب',
          'Amount exceeds the supported account limit',
        ),
      );
    }
    return value.toInt();
  }

  /// Sums confirmed customer money movements by their effective time.
  Future<int> netCustomerCollections({
    required String merchantId,
    required String? branchId,
    required String currency,
    required DateTime start,
    required DateTime end,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT m.signed_amount
      FROM money_account_movements m
      WHERE m.merchant_id = ? AND m.currency = ?
        AND m.effective_at >= ? AND m.effective_at < ?
        ${branchId == null ? '' : 'AND m.branch_id = ?'}
        AND (
          (m.kind IN ('sale', 'customer_receipt') AND m.signed_amount > 0)
          OR (m.kind IN ('sale_cancellation', 'customer_refund') AND m.signed_amount < 0)
          OR (
            m.kind IN ('$chequeClearance', '$chequeReversal') AND EXISTS (
              SELECT 1 FROM payment_cheques c
              WHERE c.merchant_id = m.merchant_id AND c.branch_id = m.branch_id
                AND c.account_id = m.account_id AND c.currency = m.currency
                AND c.party_type = 'customer'
                AND (
                  (m.kind = '$chequeClearance' AND c.clearing_payment_id = m.transaction_id
                    AND c.cleared_at = m.effective_at AND m.signed_amount = c.amount)
                  OR (m.kind = '$chequeReversal' AND c.reversal_payment_id = m.transaction_id
                    AND c.reversed_at = m.effective_at AND m.signed_amount = -c.amount)
                )
            )
          )
        )
      ''',
          variables: [
            Variable(merchantId),
            Variable(currency),
            Variable(start.toUtc()),
            Variable(end.toUtc()),
            if (branchId != null) Variable(branchId),
          ],
          readsFrom: {_db.moneyAccountMovements, _db.paymentCheques},
        )
        .get();
    return checkedMinorUnits(
      rows.fold(
        BigInt.zero,
        (total, row) => total + BigInt.from(row.read<int>('signed_amount')),
      ),
    );
  }

  Future<void> post({
    required String merchantId,
    required String branchId,
    required String accountId,
    required String transactionId,
    required String kind,
    required int signedAmount,
    required DateTime effectiveAt,
    String? currency,
    String? actorId,
    String? deviceId,
    String? sessionId,
    String? reversesChequePaymentId,
  }) => _db.transaction(() async {
    if (transactionId.isEmpty ||
        kind.isEmpty ||
        kind == 'legacy_checkpoint' ||
        (signedAmount == 0 && kind != 'opening')) {
      throw ArgumentError(
        l10n(
          'حركة الحساب تحتاج معرّفًا ومبلغًا صالحًا',
          'Account movement requires a valid identifier and amount',
        ),
      );
    }
    final opening = kind == 'opening';
    final reversingCheque = kind == chequeReversal;
    if (reversingCheque != (reversesChequePaymentId != null)) {
      throw ArgumentError(
        l10n(
          'عكس الشيك يتطلب مرجع حركة التصفية',
          'Cheque reversal requires the original clearance movement reference',
        ),
      );
    }
    final account =
        await (_db.select(_db.moneyAccounts)..where(
              (a) =>
                  a.id.equals(accountId) &
                  a.merchantId.equals(merchantId) &
                  a.branchId.equals(branchId),
            ))
            .getSingleOrNull();
    final branch =
        await (_db.select(_db.branches)..where(
              (b) => b.id.equals(branchId) & b.merchantId.equals(merchantId),
            ))
            .getSingleOrNull();
    if (account == null ||
        (!opening && !reversingCheque && !account.isActive) ||
        branch == null ||
        branch.status != 'active') {
      throw StateError(
        l10n(
          'الحساب غير متاح للترحيل في هذا الفرع',
          'This account is not available for posting in this branch',
        ),
      );
    }
    final merchant = await (_db.select(
      _db.merchants,
    )..where((m) => m.id.equals(merchantId))).getSingle();
    if (currency != null && merchant.currency != currency) {
      throw StateError(
        l10n(
          'عملة الحركة لا تطابق عملة الحساب',
          'Movement currency does not match the account currency',
        ),
      );
    }
    if (reversesChequePaymentId != null) {
      final original =
          await (_db.select(_db.moneyAccountMovements)..where(
                (movement) =>
                    movement.merchantId.equals(merchantId) &
                    movement.branchId.equals(branchId) &
                    movement.accountId.equals(accountId) &
                    movement.transactionId.equals(reversesChequePaymentId) &
                    movement.kind.equals(chequeClearance),
              ))
              .getSingleOrNull();
      if (original == null ||
          original.signedAmount != -signedAmount ||
          original.currency != merchant.currency) {
        throw StateError(
          l10n(
            'حركة عكس الشيك لا تطابق التصفية الأصلية',
            'Cheque reversal movement does not match the original clearance',
          ),
        );
      }
    }
    final nextBalance = checkedMinorUnits(
      BigInt.from(account.currentBalance) + BigInt.from(signedAmount),
    );
    final now = DateTime.now();
    final prior =
        await (_db.select(_db.moneyAccountMovements)
              ..where(
                (m) =>
                    m.merchantId.equals(merchantId) &
                    m.branchId.equals(branchId) &
                    m.accountId.equals(accountId),
              )
              ..limit(1))
            .getSingleOrNull();
    if (opening && (prior != null || account.currentBalance != 0)) {
      throw StateError(
        l10n(
          'الرصيد الافتتاحي للحساب سبق تسجيله',
          'Opening balance for this account has already been recorded',
        ),
      );
    }
    if (!opening && prior == null) {
      // This is the balance carried forward when the ledger first sees a
      // legacy account. Its earlier activity is still in the old documents.
      await _db
          .into(_db.moneyAccountMovements)
          .insert(
            MoneyAccountMovementsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: branchId,
              accountId: accountId,
              transactionId: accountId,
              kind: 'legacy_checkpoint',
              signedAmount: account.currentBalance,
              currency: merchant.currency,
              effectiveAt: now,
              recordedAt: Value(now),
            ),
          );
    }
    final attribution = await _resolveAttribution(
      merchantId,
      branchId,
      actorId: actorId,
      deviceId: deviceId,
      drawer: account.type == 'cash' && !opening && !reversingCheque,
    );
    await _db
        .into(_db.moneyAccountMovements)
        .insert(
          MoneyAccountMovementsCompanion.insert(
            id: _uuid.v4(),
            merchantId: merchantId,
            branchId: branchId,
            accountId: accountId,
            transactionId: transactionId,
            kind: kind,
            signedAmount: signedAmount,
            currency: merchant.currency,
            shiftId: Value(attribution.shiftId),
            actorId: Value(attribution.actorId),
            deviceId: Value(attribution.deviceId),
            sessionId: Value(
              attribution.actorId != null && attribution.deviceId != null
                  ? sessionId
                  : null,
            ),
            effectiveAt: effectiveAt,
            recordedAt: Value(now),
          ),
        );
    await (_db.update(
      _db.moneyAccounts,
    )..where((a) => a.id.equals(accountId))).write(
      MoneyAccountsCompanion(
        currentBalance: Value(nextBalance),
        updatedAt: Value(now),
      ),
    );
  });

  Future<({String? actorId, String? deviceId, String? shiftId})>
  _resolveAttribution(
    String merchantId,
    String branchId, {
    required String? actorId,
    required String? deviceId,
    required bool drawer,
  }) async {
    final actor = actorId == null
        ? null
        : await (_db.select(_db.users)..where(
                (u) =>
                    u.id.equals(actorId) &
                    u.merchantId.equals(merchantId) &
                    u.branchId.equals(branchId) &
                    u.isActive.equals(true),
              ))
              .getSingleOrNull();
    final device = deviceId == null
        ? null
        : await (_db.select(_db.devices)..where(
                (d) =>
                    d.id.equals(deviceId) &
                    d.merchantId.equals(merchantId) &
                    d.branchId.equals(branchId) &
                    d.isActive.equals(true),
              ))
              .getSingleOrNull();
    String? shiftId;
    if (drawer && actor != null && device != null) {
      final shift =
          await (_db.select(_db.cashShifts)..where(
                (s) =>
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId) &
                    s.userId.equals(actor.id) &
                    s.deviceId.equals(device.id) &
                    s.status.equals('open'),
              ))
              .getSingleOrNull();
      shiftId = shift?.id;
    }
    return (actorId: actor?.id, deviceId: device?.id, shiftId: shiftId);
  }
}
