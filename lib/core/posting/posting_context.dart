const postingBundleEntityType = 'posting_bundle';
const saleCheckoutAction = 'sale.checkout';
const purchaseReceiveAction = 'purchase.receive';
const stockCountPostAction = 'stock_count.post';
const expenseRecordAction = 'expense.record';
const expenseReverseAction = 'expense.reverse';
const shiftOpenAction = 'shift.open';
const shiftCloseAction = 'shift.close';
const saleReturnAction = 'sale.return';
const purchaseReturnAction = 'purchase.return';
const saleExchangeAction = 'sale.exchange';
const saleVoidAction = 'sale.void';
const purchaseVoidAction = 'purchase.void';
const invoiceNotesCorrectionAction = 'invoice.notes.correct';
const salePriceCreditAction = 'sale.price.credit';
const purchasePriceCreditAction = 'purchase.price.credit';
const historicalReturnPriceCreditAction = 'sale.return.historical_cost_credit';
const branchBusinessTimeChangeAction = 'branch.business_time.change';

bool isInvoicePriceCreditAction(String action) =>
    action == salePriceCreditAction || action == purchasePriceCreditAction;

typedef DocumentAllocator = Future<String> Function(
  String documentType,
  String documentId,
);

class PostingContext {
  const PostingContext({
    required this.merchantId,
    required this.branchId,
    required this.deviceId,
    required this.writerEpoch,
    required this.actorId,
    required this.sessionId,
    this.shiftId,
  }) : _allocator = null;

  PostingContext._withAllocator(PostingContext context, this._allocator)
    : merchantId = context.merchantId,
      branchId = context.branchId,
      deviceId = context.deviceId,
      writerEpoch = context.writerEpoch,
      actorId = context.actorId,
      sessionId = context.sessionId,
      shiftId = context.shiftId;

  final String merchantId, branchId, deviceId, actorId, sessionId;
  final int writerEpoch;
  final String? shiftId;
  final DocumentAllocator? _allocator;

  Future<String> allocateDocumentNumber({
    required String documentType,
    required String documentId,
  }) {
    final allocator = _allocator;
    if (allocator == null) {
      throw StateError('Document allocation is available only during posting');
    }
    return allocator(documentType, documentId);
  }

  PostingContext withAllocator(DocumentAllocator allocator) =>
      PostingContext._withAllocator(this, allocator);
}

class PostingRequest {
  const PostingRequest({
    required this.transactionId,
    required this.action,
    required this.payloadHash,
    this.approvalId,
    this.merchantId,
    this.branchId,
    this.sessionId,
    this.checkoutTerms,
    this.expenseTerms,
    this.returnTerms,
    this.shiftCloseTerms,
  });
  final String transactionId, action, payloadHash;
  final String? approvalId;
  final String? merchantId, branchId, sessionId;
  final CheckoutApprovalTerms? checkoutTerms;
  final ExpenseApprovalTerms? expenseTerms;
  final ReturnApprovalTerms? returnTerms;
  final ShiftCloseApprovalTerms? shiftCloseTerms;
}

class PostingApprovalTerms {
  const PostingApprovalTerms({
    required this.documentRevision,
    required this.amountMinor,
    required this.currency,
  });

  final String documentRevision;
  final int amountMinor;
  final String currency;
}

class ShiftCloseApprovalTerms extends PostingApprovalTerms {
  const ShiftCloseApprovalTerms({required super.documentRevision, required super.amountMinor, required super.currency});
}

class ExpenseApprovalTerms extends PostingApprovalTerms {
  const ExpenseApprovalTerms({
    required super.documentRevision,
    required super.amountMinor,
    required super.currency,
    required this.categoryName,
    this.shiftId,
  });

  final String categoryName;
  final String? shiftId;
}

class ReturnApprovalTerms extends PostingApprovalTerms {
  const ReturnApprovalTerms({
    required super.documentRevision,
    required super.amountMinor,
    required super.currency,
    required this.description,
    this.shiftId,
  });

  final String description;
  final String? shiftId;
}

class CheckoutApprovalTerms extends PostingApprovalTerms {
  const CheckoutApprovalTerms({
    required super.documentRevision,
    required super.amountMinor,
    required super.currency,
    required this.catalogGrossMinor,
    required this.discountMinor,
    this.catalogPricesKnown = true,
    this.priceChanged = false,
    this.amountsValid = true,
  });

  final int catalogGrossMinor;
  final int discountMinor;
  final bool catalogPricesKnown;
  final bool priceChanged;
  final bool amountsValid;
}

abstract interface class PostingAuthority {
  String captureSession();

  /// Resolves a verified current session and writer scope for this request.
  Future<PostingContext> resolve(PostingRequest request, String sessionId);

  /// Checks policy and consumes any required approval using the gateway database.
  Future<void> authorize(PostingRequest request, PostingContext context);

  void verifyCurrentSession(PostingContext context);
}

abstract interface class CheckoutAuthorization {
  String captureSession();

  Future<PostingContext> authorizeCheckout({
    required String merchantId,
    required String branchId,
    required String sessionId,
    String? cashierId,
    String? deviceId,
  });

  /// Returns true only for an exact retry of a committed approved sale.
  Future<bool> authorizeCheckoutRequest(
    PostingRequest request,
    PostingContext context,
  );

  void verifyCurrentSession(PostingContext context);
}

class PostingCommit {
  const PostingCommit({
    required this.effects,
    this.dependencies = const [],
    this.effectiveAt,
  });
  final Map<String, Object?> effects;
  final List<String> dependencies;
  final DateTime? effectiveAt;
}

class PostedDocument {
  const PostedDocument({
    required this.documentType,
    required this.documentId,
    required this.number,
  });
  final String documentType, documentId, number;
  Map<String, Object?> toJson() => {
    'document_type': documentType,
    'document_id': documentId,
    'number': number,
  };
}

class PostingReceipt {
  const PostingReceipt({
    required this.transactionId,
    required this.eventId,
    required this.documents,
  });
  final String transactionId, eventId;
  final List<PostedDocument> documents;
}
