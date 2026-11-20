import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/party_transaction.dart';

/// Records the invoice and its initial settlement within the issuing transaction.
class InvoicePartyLedger {
  InvoicePartyLedger(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<void> record({
    required String merchantId,
    required String branchId,
    required PartyType partyType,
    required String partyId,
    required String invoiceId,
    required String invoiceNumber,
    required Money total,
    required Money outstanding,
    required DateTime issuedAt,
  }) async {
    if (total.currency != outstanding.currency ||
        total.isNegative ||
        outstanding.isNegative ||
        outstanding > total) {
      throw ArgumentError('قيمة الفاتورة لا تتطابق مع تسويتها والمتبقي عليها');
    }
    if (total.isZero) return;

    final customerInvoice = partyType == PartyType.customer;
    final settled = (total - outstanding).minorUnits;
    PartyTransactionsCompanion entry(
      PartyTransactionType type,
      int amount,
      TransactionDirection direction,
      String notes,
    ) => PartyTransactionsCompanion.insert(
      id: _uuid.v4(),
      merchantId: merchantId,
      branchId: branchId,
      partyType: partyType.toDbString(),
      partyId: partyId,
      transactionType: type.toDbString(),
      amount: amount,
      direction: direction.toDbString(),
      referenceId: Value(invoiceId),
      notes: Value(notes),
      createdAt: Value(issuedAt),
    );

    await _db.batch(
      (batch) => batch.insertAll(_db.partyTransactions, [
        entry(
          PartyTransactionType.invoice,
          total.minorUnits,
          customerInvoice
              ? TransactionDirection.debit
              : TransactionDirection.credit,
          'فاتورة $invoiceNumber',
        ),
        if (settled > 0)
          entry(
            PartyTransactionType.invoiceSettlement,
            settled,
            customerInvoice
                ? TransactionDirection.credit
                : TransactionDirection.debit,
            'تسوية عند إصدار الفاتورة $invoiceNumber',
          ),
      ]),
    );
  }
}
