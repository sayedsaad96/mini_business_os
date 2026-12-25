import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../activation/domain/models/device_licence.dart';
import '../../../activation/domain/services/device_licence_store.dart';
import '../../../sync/domain/models/device_sync_status.dart';
import '../../domain/models/staff_session.dart';
import '../../domain/models/user_role.dart';
import '../../domain/services/staff_auth_service.dart';
import 'local_posting_approvals.dart';

/// Resolves the actor from the current device session and its stored membership.
class LocalPostingAuthorizer
    implements PostingAuthority, CheckoutAuthorization {
  LocalPostingAuthorizer(
    this._db,
    this._auth,
    this._approvals, {
    this._licenceStore,
    this._licenceVerifier,
  });

  final AppDatabase _db;
  final StaffAuthService _auth;
  final LocalPostingApprovals _approvals;

  /// When wired, production devices must present a currently usable signed
  /// licence for every posting. Unwired (demo/tests) keeps local behaviour.
  final DeviceLicenceStore? _licenceStore;
  final DeviceLicenceVerifier? _licenceVerifier;
  static const _invoiceRevisionHistory = 'invoice.revisions.read';
  static const _licenceRequiredMessage =
      'ترخيص الجهاز مطلوب للترحيل. وصّل الجهاز بالإنترنت لتجديد الترخيص.';
  static const _licenceUnverifiableMessage =
      'تعذّر التحقق من ترخيص الجهاز. وصّل الجهاز بالإنترنت للتجديد أو حدّث التطبيق.';
  static const _ownerDeviceMessage =
      'جهاز اقتران المالك غير مصرح له بترحيل العمليات التشغيلية.';
  static const _disabledStaffMessage =
      'تم إيقاف صلاحية هذا المستخدم. تم حفظ العمليات السابقة، ولا يمكن تنفيذ عمليات جديدة.';
  static const _mustChangePinMessage =
      'يلزم تغيير رمز PIN المؤقت قبل متابعة العمل';
  static const _disabledDeviceMessage =
      'تم إيقاف صلاحية هذا الجهاز. تم حفظ العمليات السابقة، ولا يمكن تنفيذ عمليات جديدة.';
  static const _recoveryRequiredMessage =
      'انتهت صلاحية جلسة الكتابة على هذا الجهاز. شغّل المزامنة لاستعادة العمليات قبل تنفيذ عمليات جديدة.';
  static const _staleEpochMessage =
      'تغيّرت صلاحية الكتابة على هذا الجهاز. شغّل المزامنة لتحديث الترخيص.';
  static const _clockRollbackMessage =
      'ساعة الجهاز غير متوافقة مع وقت الخادم. صحّح وقت الجهاز ثم أعد المحاولة.';
  static const _untrustedStatusMessage =
      'تعذّر التحقق من حالة الجهاز الموثوقة. شغّل المزامنة ثم أعد المحاولة.';
  static const _restoreReconciliationRequiredMessage =
      'تمت استعادة نسخة احتياطية لهذا الفرع السحابي. يلزم الاتصال بالخادم وإتمام المصالحة السحابية قبل تسجيل عمليات جديدة (القراءة والتصدير متاحان فقط).';
  static const _clockTolerance = Duration(minutes: 5);

  @override
  String captureSession() =>
      _auth.activeSession?.id ??
      (throw StateError('سجّل الدخول إلى جلسة الموظف أولًا'));

  Future<PostingContext> authorizeInvoiceRevisionHistory({
    required String merchantId,
    required String branchId,
  }) => _resolve(
    merchantId: merchantId,
    branchId: branchId,
    sessionId: captureSession(),
    action: _invoiceRevisionHistory,
  );

  Future<PostingContext> authorizeInvoicePricePreview({
    required String merchantId,
    required String branchId,
    required String sessionId,
    required bool purchase,
  }) => _resolve(
    merchantId: merchantId,
    branchId: branchId,
    sessionId: sessionId,
    action: purchase ? purchasePriceCreditAction : salePriceCreditAction,
  );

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
    _requireSupportedAction(request);
    return _resolve(
      merchantId: request.merchantId,
      branchId: request.branchId,
      sessionId: sessionId,
      action: request.action,
      shiftId: request.returnTerms?.shiftId,
    );
  }

  @override
  Future<void> authorize(PostingRequest request, PostingContext context) async {
    _requireSupportedAction(request);
    verifyCurrentSession(context);
    await _resolve(
      merchantId: request.merchantId ?? context.merchantId,
      branchId: request.branchId ?? context.branchId,
      sessionId: request.sessionId ?? context.sessionId,
      cashierId: context.actorId,
      deviceId: context.deviceId,
      action: request.action,
    );
    if (request.action == saleCheckoutAction ||
        request.action == expenseRecordAction ||
        request.returnTerms != null ||
        request.shiftCloseTerms != null) {
      await _approvals.authorize(request, context);
    }
  }

  @override
  Future<bool> authorizeCheckoutRequest(
    PostingRequest request,
    PostingContext context,
  ) => _approvals.authorize(request, context, allowSaleReplay: true);

  void _requireSupportedAction(PostingRequest request) {
    final supported = switch (request.action) {
      saleCheckoutAction => request.checkoutTerms != null,
      expenseRecordAction => request.expenseTerms != null,
      shiftCloseAction => request.shiftCloseTerms != null,
      saleReturnAction ||
      purchaseReturnAction ||
      saleExchangeAction ||
      saleVoidAction ||
      purchaseVoidAction ||
      salePriceCreditAction ||
      purchasePriceCreditAction => request.returnTerms != null,
      expenseReverseAction ||
      shiftOpenAction ||
      purchaseReceiveAction ||
      stockCountPostAction => request.approvalId == null,
      invoiceNotesCorrectionAction ||
      branchBusinessTimeChangeAction ||
      historicalReturnPriceCreditAction =>
        request.approvalId == null && request.returnTerms == null,
      _ => false,
    };
    if (!supported) {
      throw StateError('هذا الإجراء يحتاج سياسة ترحيل معتمدة');
    }
  }

  Future<PostingContext> _resolve({
    String? merchantId,
    String? branchId,
    required String sessionId,
    String action = saleCheckoutAction,
    String? shiftId,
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
      SELECT u.role,
             CASE WHEN u.is_active = 1 AND u.disabled_at IS NULL THEN 1 ELSE 0 END AS authorised,
             u.must_change_pin
      FROM users u
      JOIN branches b ON b.id = ? AND b.merchant_id = u.merchant_id AND b.status = 'active'
      JOIN devices d ON d.branch_id = b.id AND d.merchant_id = b.merchant_id AND d.is_active = 1
      WHERE u.id = ? AND u.merchant_id = ? AND d.id = ?
        AND (
          EXISTS (
            SELECT 1 FROM user_branch_memberships m
            WHERE m.user_id = u.id AND m.merchant_id = u.merchant_id AND m.branch_id = b.id
          )
          OR (
            NOT EXISTS (
              SELECT 1 FROM user_branch_memberships m
              WHERE m.user_id = u.id AND m.merchant_id = u.merchant_id
            )
            AND u.branch_id IS NOT NULL
            AND u.branch_id = b.id
          )
        )
        AND (SELECT COUNT(*) FROM devices WHERE is_active = 1) = 1
      ''',
          variables: [
            Variable(session.branchId),
            Variable(session.userId),
            Variable(session.merchantId),
            Variable(session.deviceId),
          ],
          readsFrom: {
            _db.users,
            _db.userBranchMemberships,
            _db.branches,
            _db.devices,
          },
        )
        .getSingleOrNull();
    if (membership != null &&
        (membership.data['authorised'] as int? ?? 0) != 1) {
      throw StateError(_disabledStaffMessage);
    }
    if (membership != null &&
        (membership.data['must_change_pin'] as int? ?? 0) == 1) {
      throw StateError(_mustChangePinMessage);
    }
    final allowedRoles = switch (action) {
      _invoiceRevisionHistory => UserRole.values,
      expenseReverseAction ||
      branchBusinessTimeChangeAction ||
      historicalReturnPriceCreditAction => const {UserRole.owner},
      invoiceNotesCorrectionAction ||
      salePriceCreditAction ||
      stockCountPostAction ||
      purchasePriceCreditAction => const {UserRole.owner, UserRole.manager},
      expenseRecordAction ||
      purchaseReceiveAction ||
      shiftOpenAction ||
      saleReturnAction ||
      purchaseReturnAction ||
      saleVoidAction ||
      purchaseVoidAction => const {
        UserRole.owner,
        UserRole.manager,
        UserRole.cashier,
        UserRole.accountant,
      },
      _ => const {UserRole.owner, UserRole.manager, UserRole.cashier},
    };
    if (membership == null ||
        !allowedRoles.any(
          (role) => role.name == membership.read<String>('role'),
        )) {
      throw StateError(
        'الموظف أو الجهاز غير مصرح له بهذه العملية في هذا الفرع',
      );
    }
    final writerEpoch = await _licensedWriterEpoch(session);
    await _assertTrustedAuthority(session, writerEpoch);
    final context = PostingContext(
      merchantId: session.merchantId,
      branchId: session.branchId,
      deviceId: session.deviceId,
      writerEpoch: writerEpoch,
      actorId: session.userId,
      sessionId: session.id,
      shiftId: shiftId,
    );
    verifyCurrentSession(context);
    return context;
  }

  /// Returns the writer epoch authorized by the device licence.
  ///
  /// Without a licence store (legacy/demo tests) this is the legacy single
  /// epoch behaviour. Once a store is wired, production pinning lives apart
  /// from the credentials blob, so losing the credentials or the verification
  /// key keeps the device in restricted mode instead of falling back to demo
  /// postings. Every writer licence must verify, belong to this session's
  /// merchant/branch/device, carry a writer role with a positive epoch and be
  /// inside its active grace window; anything else refuses new postings while
  /// reads, exports, backups and outbox delivery remain available.
  Future<int> _licensedWriterEpoch(StaffSession session) async {
    final store = _licenceStore;
    final verifier = _licenceVerifier;
    if (store == null) {
      if (verifier != null) {
        // A verifier without a credential store means no licence can be
        // checked; fail closed for postings.
        throw StateError(_licenceRequiredMessage);
      }
      return 1;
    }
    final credentials = store.cached ?? await store.load();
    final pinned = store.productionPinned || (credentials?.production ?? false);
    final token = credentials?.licenceToken;
    if (token == null || token.isEmpty) {
      if (pinned) throw StateError(_licenceRequiredMessage);
      return 1;
    }
    if (verifier == null) {
      throw StateError(_licenceUnverifiableMessage);
    }
    final DeviceLicence licence;
    try {
      licence = verifier.verify(token);
    } on FormatException {
      throw StateError(_licenceUnverifiableMessage);
    }
    if (!licence.isWriter) {
      throw StateError(_ownerDeviceMessage);
    }
    if (licence.merchantId != session.merchantId ||
        licence.branchId != session.branchId ||
        licence.deviceId != session.deviceId) {
      throw StateError('ترخيص الجهاز لا يطابق جلسة العمل الحالية.');
    }
    if (!licence.isUsableAt(DateTime.now())) {
      throw StateError(
        'انتهت صلاحية ترخيص الجهاز أو مهلة العمل دون اتصال. '
        'وصّل الجهاز بالإنترنت للتجديد أو جدّد الاشتراك.',
      );
    }
    return licence.writerEpoch;
  }

  Future<String?> _readSyncMeta(String key) async {
    final row = await (_db.select(_db.syncMeta)
          ..where((table) => table.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  /// Applies trusted reconnect metadata recorded by sync before allowing a new
  /// posting: device/epoch recovery state, entitlement grace and clock rollback.
  /// Without any recorded reference (demo/local tests) legacy behaviour stays.
  Future<void> _assertTrustedAuthority(
    StaffSession session,
    int writerEpoch,
  ) async {
    final reconciliationRequired =
        await _readSyncMeta('restore_reconciliation_required') == 'true';
    if (reconciliationRequired) {
      throw StateError(_restoreReconciliationRequiredMessage);
    }

    final statusRaw = await _readSyncMeta('device_status');
    if (statusRaw != null) {
      final DeviceSyncStatus status;
      try {
        status = DeviceSyncStatus.fromJson(
          Map<String, dynamic>.from(jsonDecode(statusRaw) as Map),
        );
      } catch (_) {
        throw StateError(_untrustedStatusMessage);
      }
      final matchesSession =
          status.merchantId == session.merchantId &&
          status.branchId == session.branchId &&
          status.deviceId == session.deviceId;
      if (matchesSession) {
        if (!status.deviceActive) {
          throw StateError(_disabledDeviceMessage);
        }
        if (status.recoveryAllowed || !status.epochActive) {
          throw StateError(_recoveryRequiredMessage);
        }
        if (status.deviceRole != 'owner' &&
            status.writerEpoch > 0 &&
            status.writerEpoch != writerEpoch) {
          throw StateError(_staleEpochMessage);
        }
        if (!status.entitlementGraceOpen) {
          throw StateError(
            'انتهت صلاحية ترخيص الجهاز أو مهلة العمل دون اتصال. '
            'وصّل الجهاز بالإنترنت للتجديد أو جدّد الاشتراك.',
          );
        }
      }
    }

    final serverTimeRaw = await _readSyncMeta('server_time');
    final rollback = await _readSyncMeta('clock_rollback') == 'true';
    final serverTime = serverTimeRaw == null
        ? null
        : DateTime.tryParse(serverTimeRaw)?.toUtc();
    if (rollback) {
      throw StateError(_clockRollbackMessage);
    }
    if (serverTime != null &&
        DateTime.now().toUtc().isBefore(
          serverTime.subtract(_clockTolerance),
        )) {
      throw StateError(_clockRollbackMessage);
    }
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
