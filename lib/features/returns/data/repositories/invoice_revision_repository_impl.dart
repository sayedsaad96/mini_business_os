import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../auth/data/services/local_posting_authorizer.dart';
import '../../domain/models/invoice_revision.dart';
import '../../domain/models/invoice_price_correction.dart';
import '../../domain/models/sale_price_correction.dart';
import '../../domain/repositories/invoice_revision_repository.dart';
import '../services/invoice_price_corrections.dart';

class InvoiceRevisionRepositoryImpl implements InvoiceRevisionRepository {
  InvoiceRevisionRepositoryImpl(this._db, this._gateway, this._authority);

  final AppDatabase _db;
  final PostingGateway _gateway;
  final LocalPostingAuthorizer _authority;
  late final _priceCorrections = InvoicePriceCorrections(_db, _authority);

  @override
  Future<SalePriceCorrectionQuote> previewSalePriceCorrection({
    required InvoiceRevisionTarget target,
    required String itemId,
    required Money unitPrice,
    bool creditCustomerBalance = false,
    String? refundAccountId,
  }) => _previewPrice(
    InvoiceKind.sale,
    target,
    itemId,
    unitPrice,
    creditCustomerBalance: creditCustomerBalance,
    refundAccountId: refundAccountId,
  );

  @override
  Future<InvoiceRevision> correctSalePrice(SalePriceCorrection correction, {String? approvalId}) =>
      _correctPrice(InvoiceKind.sale, correction, approvalId);

  @override
  Future<InvoicePriceCorrectionQuote> previewPurchasePriceCorrection({
    required InvoiceRevisionTarget target,
    required String itemId,
    required Money unitPrice,
    bool creditSupplierBalance = false,
    String? refundAccountId,
  }) => _previewPrice(
    InvoiceKind.purchase,
    target,
    itemId,
    unitPrice,
    creditSupplierBalance: creditSupplierBalance,
    refundAccountId: refundAccountId,
  );

  @override
  Future<InvoiceRevision> correctPurchasePrice(InvoicePriceCorrection correction, {String? approvalId}) =>
      _correctPrice(InvoiceKind.purchase, correction, approvalId);

  Future<InvoicePriceCorrectionQuote> _previewPrice(
    InvoiceKind kind,
    InvoiceRevisionTarget target,
    String itemId,
    Money unitPrice, {
    bool creditCustomerBalance = false,
    bool creditSupplierBalance = false,
    String? refundAccountId,
  }) async {
    if (target.kind != kind) {
      throw StateError(
        l10n(
          'نوع الفاتورة لا يطابق طلب التصحيح',
          'Invoice type does not match the correction request',
        ),
      );
    }
    return _priceCorrections.preview(
      target,
      itemId,
      unitPrice,
      creditCustomerBalance: creditCustomerBalance,
      creditSupplierBalance: creditSupplierBalance,
      refundAccountId: refundAccountId,
    );
  }

  Future<InvoiceRevision> _correctPrice(
    InvoiceKind kind, InvoicePriceCorrection correction, String? approvalId,
  ) async {
    if (correction.target.kind != kind) {
      throw StateError(
        l10n(
          'نوع الفاتورة لا يطابق طلب التصحيح',
          'Invoice type does not match the correction request',
        ),
      );
    }
    return _toDomain(await _priceCorrections.post(correction, approvalId: approvalId));
  }

  @override
  Future<List<InvoiceRevision>> history(InvoiceRevisionTarget target) async {
    final context = await _authority.authorizeInvoiceRevisionHistory(
      merchantId: target.merchantId,
      branchId: target.branchId,
    );
    final rows = await _scopedHistory(target).get();
    _authority.verifyCurrentSession(context);
    return List.unmodifiable(rows.map(_toDomain));
  }

  @override
  Future<InvoiceRevision> correctNotes(InvoiceNoteCorrection correction) async {
    final target = correction.target;
    final sessionId = _authority.captureSession();
    final notes = _normalizeNote(correction.notes);
    final reason = correction.reason.trim();
    if ([
          correction.id,
          target.invoiceId,
          reason,
        ].any((text) => text.trim().isEmpty) ||
        (correction.previousRevisionId?.trim().isEmpty ?? false) ||
        (notes?.length ?? 0) > InvoiceNoteCorrection.maxNoteLength ||
        reason.length > InvoiceNoteCorrection.maxReasonLength) {
      throw ArgumentError(
        l10n(
          'بيانات تصحيح الملاحظة غير مكتملة أو تتجاوز الحد المسموح',
          'Note correction details are incomplete or exceed the allowed limit',
        ),
      );
    }
    final transactionId = 'invoice-revision/${correction.id}';
    final hash = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              target.kind.name,
              target.invoiceId,
              target.merchantId,
              target.branchId,
              correction.previousRevisionId,
              notes,
              reason,
            ]),
          ),
        )
        .toString();
    InvoiceRevisionEntry? written;
    await _gateway.post(
      PostingRequest(
        transactionId: transactionId,
        action: invoiceNotesCorrectionAction,
        payloadHash: hash,
        merchantId: target.merchantId,
        branchId: target.branchId,
        sessionId: sessionId,
      ),
      (context) async {
        final head = await (_scopedHistory(target)..limit(1)).getSingleOrNull();
        if (head?.id != correction.previousRevisionId) {
          throw StateError(
            l10n(
              'تغيّر سجل الملاحظات. حدّث السجل قبل التصحيح',
              'Note history has changed. Refresh before correcting',
            ),
          );
        }
        final snapshot = await _loadSource(target);
        final before = head == null
            ? snapshot.notes
            : _toDomain(head).notesAfter;
        if (_normalizeNote(before) == notes) {
          throw StateError(
            l10n(
              'يرجى تغيير الملاحظة قبل تسجيل التصحيح',
              'Please change the note before saving the correction',
            ),
          );
        }
        final now = DateTime.now();
        final row = await _db
            .into(_db.invoiceRevisions)
            .insertReturning(
              InvoiceRevisionsCompanion.insert(
                id: correction.id,
                merchantId: context.merchantId,
                branchId: context.branchId,
                invoiceKind: target.kind.name,
                invoiceId: target.invoiceId,
                revisionNumber: (head?.revisionNumber ?? 0) + 1,
                previousRevisionId: Value(head?.id),
                beforeSnapshot: snapshot.encode(notes: before),
                afterSnapshot: snapshot.encode(notes: notes),
                reason: reason,
                actorId: context.actorId,
                deviceId: context.deviceId,
                createdAt: now,
                businessTransactionId: transactionId,
              ),
            );
        written = row;
        return PostingCommit(
          effects: {'invoice_revision': row.toJson()},
          effectiveAt: now,
        );
      },
    );
    final row =
        written ??
        await (_scopedHistory(target)
              ..where((row) => row.businessTransactionId.equals(transactionId)))
            .getSingle();
    if (_authority.captureSession() != sessionId) {
      throw StateError(
        l10n(
          'تغيّرت جلسة الموظف أثناء العملية',
          'Staff session changed during the operation',
        ),
      );
    }
    return _toDomain(row);
  }

  SimpleSelectStatement<$InvoiceRevisionsTable, InvoiceRevisionEntry>
  _scopedHistory(InvoiceRevisionTarget target) =>
      _db.select(_db.invoiceRevisions)
        ..where(
          (row) =>
              row.merchantId.equals(target.merchantId) &
              row.branchId.equals(target.branchId) &
              row.invoiceKind.equals(target.kind.name) &
              row.invoiceId.equals(target.invoiceId),
        )
        ..orderBy([(row) => OrderingTerm.desc(row.revisionNumber)]);

  Future<InvoiceRevisionSnapshot> _loadSource(
    InvoiceRevisionTarget target,
  ) async {
    switch (target.kind) {
      case InvoiceKind.sale:
        final source =
            await (_db.select(_db.sales)..where(
                  (row) =>
                      row.id.equals(target.invoiceId) &
                      row.merchantId.equals(target.merchantId) &
                      row.branchId.equals(target.branchId) &
                      row.status.isIn([
                        'completed',
                        'partially_returned',
                        'refunded',
                      ]),
                ))
                .getSingleOrNull();
        if (source == null) {
          throw StateError(
            l10n(
              'فاتورة البيع غير متاحة للتصحيح',
              'Sale invoice is not available for correction',
            ),
          );
        }
        final effective = await loadEffectiveSalePrices(_db, source);
        return snapshotSale(effective.sale, effective.items, notes: source.notes);
      case InvoiceKind.purchase:
        final source =
            await (_db.select(_db.purchases)..where(
                  (row) =>
                      row.id.equals(target.invoiceId) &
                      row.merchantId.equals(target.merchantId) &
                      row.branchId.equals(target.branchId) &
                      row.status.isIn(['received', 'partially_returned']),
                ))
                .getSingleOrNull();
        if (source == null) {
          throw StateError(
            l10n(
              'فاتورة الشراء غير متاحة للتصحيح',
              'Purchase invoice is not available for correction',
            ),
          );
        }
        final effective = await loadEffectivePurchasePrices(_db, source);
        return snapshotPurchase(
          effective.purchase, effective.items, notes: source.notes,
        );
    }
  }

  InvoiceRevision _toDomain(InvoiceRevisionEntry row) => InvoiceRevision(
    id: row.id,
    revisionNumber: row.revisionNumber,
    previousRevisionId: row.previousRevisionId,
    notesBefore: InvoiceRevisionSnapshot.decode(row.beforeSnapshot).notes,
    notesAfter: InvoiceRevisionSnapshot.decode(row.afterSnapshot).notes,
    reason: row.reason,
    actorId: row.actorId,
    createdAt: row.createdAt,
    creditAmountMinor: row.creditAmount,
    customerBalanceCreditMinor: row.customerBalanceCreditAmount,
    supplierBalanceCreditMinor: row.supplierBalanceCreditAmount,
    refundAmountMinor: row.refundAmount,
  );

  String? _normalizeNote(String? notes) {
    final trimmed = notes?.trim();
    return trimmed == '' ? null : trimmed;
  }
}
