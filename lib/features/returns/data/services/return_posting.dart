import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/posting_accounts.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../domain/models/return_item_record.dart';
import '../../domain/models/return_record.dart';

class ReturnPosting {
  ReturnPosting(this._db, this._authority)
    : _gateway = PostingGateway(_db, _authority);

  final AppDatabase _db;
  final PostingAuthority _authority;
  final PostingGateway _gateway;

  String captureSession() => _authority.captureSession();

  /// The caller builds the request and invokes this method in the same database transaction.
  Future<void> post({
    required PostingRequest draft,
    required Iterable<String> accountIds,
    Future<void> Function()? validateNewDraft,
    required Future<PostingCommit> Function(PostingContext) apply,
  }) async {
    final context = await _authority.resolve(draft, draft.sessionId!);
    final receipt =
        await (_db.select(_db.postingReceipts)..where(
              (row) =>
                  row.merchantId.equals(context.merchantId) &
                  row.transactionId.equals(draft.transactionId),
            ))
            .getSingleOrNull();
    if (receipt != null) {
      final approvalId = draft.approvalId;
      if (approvalId != null) {
        final grant =
            await (_db.select(_db.postingApprovals)..where(
                  (row) =>
                      row.id.equals(approvalId) &
                      row.sessionId.equals(context.sessionId) &
                      row.consumedTransactionId.equals(draft.transactionId),
                ))
                .getSingleOrNull();
        if (grant == null) {
          throw StateError(
            l10n(
              'الموافقة تخص جلسة ترحيل مختلفة',
              'Approval belongs to a different posting session',
            ),
          );
        }
      }
      await _gateway.post(draft, apply);
      return;
    }
    await validateNewDraft?.call();
    final shiftId = await PostingAccounts(_db)
        .requireOpenDrawerShift(context, accountIds);
    final terms = draft.returnTerms!;
    await _gateway.post(
      PostingRequest(
        transactionId: draft.transactionId,
        action: draft.action,
        payloadHash: draft.payloadHash,
        merchantId: draft.merchantId,
        branchId: draft.branchId,
        sessionId: draft.sessionId,
        approvalId: draft.approvalId,
        returnTerms: ReturnApprovalTerms(
          documentRevision: terms.documentRevision,
          amountMinor: terms.amountMinor,
          currency: terms.currency,
          description: terms.description,
          shiftId: shiftId,
        ),
      ),
      apply,
    );
  }

  Future<List<Object?>> sourceHistory(
    String merchantId,
    String branchId,
    String sourceId, {
    required bool supplier,
  }) async {
    final rows =
        await (_db.select(_db.returns)
              ..where(
                (row) =>
                    row.merchantId.equals(merchantId) &
                    row.branchId.equals(branchId) &
                    row.sourceInvoiceId.equals(sourceId) &
                    row.returnType.equals(
                      supplier ? 'purchase_return' : 'sale_return',
                    ),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.id)]))
            .get();
    final allocations =
        await (_db.select(_db.paymentAllocations)
              ..where(
                (row) =>
                    row.merchantId.equals(merchantId) &
                    row.branchId.equals(branchId) &
                    row.invoiceId.equals(sourceId) &
                    row.partyType.equals(supplier ? 'supplier' : 'customer'),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.id)]))
            .get();
    return [
      [for (final row in rows) row.toJson()],
      [for (final row in allocations) row.toJson()],
    ];
  }

  static String returnHash(
    ReturnRecord record,
    List<ReturnItemRecord> items,
    String? sourceId, {
    String? replacementHash,
  }) => hash([
    'return-v1',
    record.id,
    record.merchantId,
    record.branchId,
    record.returnNumber,
    record.returnType.name,
    sourceId,
    record.sourceInvoiceNumber,
    record.partyId,
    record.partyName,
    record.subtotal.minorUnits,
    record.taxAmount.minorUnits,
    record.totalAmount.minorUnits,
    record.totalAmount.currency.code,
    record.refundMethod.name,
    record.moneyAccountId,
    record.condition.name,
    record.notes,
    record.exchangeInvoiceId,
    record.createdAt.microsecondsSinceEpoch,
    [
      for (final item in items)
        [
          item.id,
          item.returnId,
          item.sourceInvoiceItemId,
          item.productId,
          item.productName,
          item.unitId,
          item.unitName,
          item.baseUnitMultiplier,
          item.quantity.rawValue,
          item.quantity.scale,
          item.unitCost.minorUnits,
          item.unitPrice.minorUnits,
          item.totalAmount.minorUnits,
          item.condition.name,
          if (item.taxAmount?.isPositive ?? false)
            ['tax', item.taxAmount!.minorUnits],
        ],
    ],
    replacementHash,
  ]);

  static String hash(Object? value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();
}
