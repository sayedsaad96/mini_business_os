const postingBundleEntityType = 'posting_bundle';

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
  });
  final String transactionId, action, payloadHash;
  final String? approvalId;
}

abstract interface class PostingAuthority {
  /// Resolves a verified current session and writer scope for this request.
  Future<PostingContext> resolve(PostingRequest request);

  /// Checks policy and consumes any required approval using the gateway database.
  Future<void> authorize(PostingRequest request, PostingContext context);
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
