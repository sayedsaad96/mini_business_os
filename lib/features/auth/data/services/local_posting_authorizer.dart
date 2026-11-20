import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/posting/posting_context.dart';
import '../../domain/services/staff_auth_service.dart';
import 'local_posting_approvals.dart';

/// Resolves the actor from the current device session and its stored membership.
class LocalPostingAuthorizer
    implements PostingAuthority, CheckoutAuthorization {
  LocalPostingAuthorizer(this._db, this._auth, this._approvals);

  final AppDatabase _db;
  final StaffAuthService _auth;
  final LocalPostingApprovals _approvals;

  @override
  String captureSession() =>
      _auth.activeSession?.id ??
      (throw StateError('سجّل الدخول إلى جلسة الموظف أولًا'));

  @override
  Future<PostingContext> authorizeCheckout({
    required String merchantId,
    required String branchId,
    required String sessionId,
    String? cashierId,
    String? deviceId,
  }) => _resolve(
    merchantId: merchantId,
    branchId: branchId,
    sessionId: sessionId,
    cashierId: cashierId,
    deviceId: deviceId,
  );

  @override
  Future<PostingContext> resolve(PostingRequest request, String sessionId) {
    _requireCheckoutAction(request);
    return _resolve(
      merchantId: request.merchantId,
      branchId: request.branchId,
      sessionId: sessionId,
    );
  }

  @override
  Future<void> authorize(PostingRequest request, PostingContext context) async {
    _requireCheckoutAction(request);
    verifyCurrentSession(context);
    await _resolve(
      merchantId: request.merchantId ?? context.merchantId,
      branchId: request.branchId ?? context.branchId,
      sessionId: request.sessionId ?? context.sessionId,
      cashierId: context.actorId,
      deviceId: context.deviceId,
    );
    await _approvals.authorize(request, context);
  }

  @override
  Future<bool> authorizeCheckoutRequest(
    PostingRequest request,
    PostingContext context,
  ) => _approvals.authorize(request, context, allowSaleReplay: true);

  void _requireCheckoutAction(PostingRequest request) {
    if (request.action != saleCheckoutAction || request.checkoutTerms == null) {
      throw StateError('هذا الإجراء يحتاج سياسة ترحيل معتمدة');
    }
  }

  Future<PostingContext> _resolve({
    String? merchantId,
    String? branchId,
    required String sessionId,
    String? cashierId,
    String? deviceId,
  }) async {
    final session = _auth.activeSession;
    if (session == null ||
        session.id != sessionId ||
        (merchantId != null && session.merchantId != merchantId) ||
        (branchId != null && session.branchId != branchId) ||
        (cashierId != null && session.userId != cashierId) ||
        (deviceId != null && session.deviceId != deviceId)) {
      throw StateError('جلسة الموظف لا تطابق العملية أو الفرع');
    }
    final membership = await _db
        .customSelect(
          '''
      SELECT u.id FROM users u
      JOIN branches b ON b.id = u.branch_id AND b.merchant_id = u.merchant_id AND b.status = 'active'
      JOIN devices d ON d.branch_id = b.id AND d.merchant_id = b.merchant_id AND d.is_active = 1
      WHERE u.id = ? AND u.merchant_id = ? AND b.id = ? AND d.id = ? AND u.is_active = 1
        AND u.role IN ('owner', 'manager', 'cashier')
        AND (SELECT COUNT(*) FROM devices WHERE is_active = 1) = 1
      ''',
          variables: [
            Variable(session.userId),
            Variable(session.merchantId),
            Variable(session.branchId),
            Variable(session.deviceId),
          ],
          readsFrom: {_db.users, _db.branches, _db.devices},
        )
        .getSingleOrNull();
    if (membership == null) {
      throw StateError('الموظف أو الجهاز غير مصرح له بالبيع في هذا الفرع');
    }
    final context = PostingContext(
      merchantId: session.merchantId,
      branchId: session.branchId,
      deviceId: session.deviceId,
      writerEpoch: 1,
      actorId: session.userId,
      sessionId: session.id,
    );
    verifyCurrentSession(context);
    return context;
  }

  @override
  void verifyCurrentSession(PostingContext context) {
    final session = _auth.activeSession;
    if (session == null ||
        session.id != context.sessionId ||
        session.userId != context.actorId ||
        session.deviceId != context.deviceId ||
        session.branchId != context.branchId ||
        session.merchantId != context.merchantId) {
      throw StateError('تغيّرت جلسة الموظف أثناء العملية');
    }
  }
}
