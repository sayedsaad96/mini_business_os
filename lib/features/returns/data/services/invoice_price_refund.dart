import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/database/posting_accounts.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../parties/domain/models/party_transaction.dart';

class InvoicePriceRefund {
  const InvoicePriceRefund(
    this.account,
    this.amount,
    this.shiftId,
    this.partyType,
  );

  final MoneyAccountEntry account;
  final Money amount;
  final String? shiftId;
  final PartyType partyType;

  static Future<InvoicePriceRefund> prepare(
    AppDatabase db,
    PostingContext context, {
    required String invoiceId,
    required String partyId,
    required PartyType partyType,
    required String accountId,
    required Money amount,
  }) async {
    final account =
        await (db.select(db.moneyAccounts)..where(
              (row) =>
                  row.id.equals(accountId) &
                  row.merchantId.equals(context.merchantId) &
                  row.branchId.equals(context.branchId) &
                  row.type.isIn(['cash', 'bank']) &
                  row.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (account == null) {
      throw StateError(
        l10n(
          'اختر خزينة أو حسابًا بنكيًا نشطًا من هذا الفرع',
          'Select an active cash drawer or bank account in this branch',
        ),
      );
    }
    if (partyType == PartyType.customer &&
        account.currentBalance < amount.minorUnits) {
      throw StateError(
        l10n(
          'رصيد الحساب لا يكفي لرد فرق السعر',
          'Account balance is insufficient to refund the price difference',
        ),
      );
    }
    final allocations = db.paymentAllocations;
    final cheques = db.paymentCheques;
    final chequeAssignments =
        await (db.select(allocations).join([
              innerJoin(
                cheques,
                cheques.clearingPaymentId.equalsExp(allocations.paymentId) &
                    cheques.merchantId.equalsExp(allocations.merchantId) &
                    cheques.branchId.equalsExp(allocations.branchId),
              ),
            ])..where(
              allocations.merchantId.equals(context.merchantId) &
                  allocations.branchId.equals(context.branchId) &
                  allocations.partyType.equals(partyType.toDbString()) &
                  allocations.partyId.equals(partyId) &
                  allocations.invoiceId.equals(invoiceId) &
                  allocations.currency.equals(amount.currency.code) &
                  cheques.status.equals('cleared'),
            ))
            .get();
    final chequeAmount = chequeAssignments.fold(
      BigInt.zero,
      (total, row) =>
          total + BigInt.from(row.readTable(allocations).signedAmount),
    );
    if (chequeAmount > BigInt.zero) {
      throw StateError(
        l10n(
          'الفاتورة لها دفعة مخصصة بشيك. اختر إضافة الفرق إلى حساب ${partyType == PartyType.supplier ? 'المورد' : 'العميل'}',
          'This invoice has a cleared cheque payment. Choose to credit the difference to the ${partyType == PartyType.supplier ? 'supplier' : 'customer'} balance',
        ),
      );
    }
    final shiftId = await PostingAccounts(db)
        .requireOpenDrawerShift(context, [accountId]);
    return InvoicePriceRefund(account, amount, shiftId, partyType);
  }

  List<Object?> get evidence => [
    account.id,
    account.name,
    account.type,
    shiftId,
  ];

  Future<Map<String, Object?>> post(
    AppDatabase db,
    PostingContext context,
    InvoiceRevisionEntry revision, {
    required String partyId,
    required DateTime effectiveAt,
  }) async {
    final supplier = partyType == PartyType.supplier;
    final counterEntry = await db
        .into(db.partyTransactions)
        .insertReturning(
          PartyTransactionsCompanion.insert(
            id: invoicePriceRefundId(revision.id, account.type),
            merchantId: context.merchantId,
            branchId: context.branchId,
            partyType: partyType.toDbString(),
            partyId: partyId,
            transactionType: 'adjustment',
            direction: supplier ? 'credit' : 'debit',
            amount: amount.minorUnits,
            referenceId: Value(revision.id),
            moneyAccountId: Value(account.id),
            notes: Value(
              supplier
                  ? l10n(
                      'استرداد فرق سعر فاتورة شراء',
                      'Purchase invoice price difference refund',
                    )
                  : l10n(
                      'ردّ فرق سعر فاتورة بيع',
                      'Sale invoice price difference refund',
                    ),
            ),
            createdAt: Value(effectiveAt),
          ),
        );
    await MoneyAccountLedger(db).post(
      merchantId: context.merchantId,
      branchId: context.branchId,
      accountId: account.id,
      transactionId: counterEntry.id,
      kind: supplier ? 'supplier_refund' : 'customer_refund',
      signedAmount: supplier ? amount.minorUnits : -amount.minorUnits,
      effectiveAt: effectiveAt,
      currency: amount.currency.code,
      actorId: context.actorId,
      deviceId: context.deviceId,
      sessionId: context.sessionId,
    );
    final movement =
        await (db.select(db.moneyAccountMovements)..where(
              (row) =>
                  row.merchantId.equals(context.merchantId) &
                  row.transactionId.equals(counterEntry.id),
            ))
            .getSingle();
    if (movement.shiftId != shiftId ||
        movement.actorId != context.actorId ||
        movement.deviceId != context.deviceId) {
      throw StateError(
        l10n(
          'تعذّر ربط رد السعر بالموظف أو الوردية الحالية',
          'Could not link the price refund to the current staff member or shift',
        ),
      );
    }
    return {
      supplier ? 'party_credit' : 'party_debit': counterEntry.toJson(),
      'money_movement': movement.toJson(),
    };
  }
}
