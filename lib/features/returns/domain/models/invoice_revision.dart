enum InvoiceKind { sale, purchase }

class InvoiceRevisionTarget {
  const InvoiceRevisionTarget({
    required this.kind,
    required this.invoiceId,
    required this.merchantId,
    required this.branchId,
  });

  final InvoiceKind kind;
  final String invoiceId, merchantId, branchId;
}

class InvoiceNoteCorrection {
  const InvoiceNoteCorrection({
    required this.id,
    required this.target,
    required this.previousRevisionId,
    required this.notes,
    required this.reason,
  });

  static const maxNoteLength = 1000;
  static const maxReasonLength = 300;

  final String id, reason;
  final InvoiceRevisionTarget target;
  final String? previousRevisionId, notes;
}

class InvoiceRevision {
  const InvoiceRevision({
    required this.id,
    required this.revisionNumber,
    required this.previousRevisionId,
    required this.notesBefore,
    required this.notesAfter,
    required this.reason,
    required this.actorId,
    required this.createdAt,
    this.creditAmountMinor,
    this.customerBalanceCreditMinor,
    this.supplierBalanceCreditMinor,
    this.refundAmountMinor,
  });

  final String id, reason, actorId;
  final int revisionNumber;
  final int? creditAmountMinor;
  final int? customerBalanceCreditMinor;
  final int? supplierBalanceCreditMinor;
  final int? refundAmountMinor;
  final String? previousRevisionId, notesBefore, notesAfter;
  final DateTime createdAt;
}
