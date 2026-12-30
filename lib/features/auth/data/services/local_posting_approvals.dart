import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/posting/posting_context.dart';
import '../../domain/models/checkout_approval_required.dart';
import '../../domain/models/policy_limit.dart';
import '../../domain/models/posting_approval_required.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/policy_repository.dart';
import '../../domain/services/staff_auth_service.dart';

class LocalPostingApprovals {
  LocalPostingApprovals(this._db, this._auth, this._policies);

  final AppDatabase _db;
  final StaffAuthService _auth;
  final PolicyRepository _policies;
  static const _lifetime = Duration(minutes: 5);

  /// Consumes a grant inside the caller's posting transaction.
  Future<bool> authorize(
    PostingRequest request,
    PostingContext context, {
    bool allowSaleReplay = false,
  }) async {
    final terms = _validate(request, context);
    final approvalId = request.approvalId;
    final grant = approvalId == null ? null : await _findGrant(approvalId);
    if (approvalId != null &&
        (grant == null || !_matches(grant, request, context, terms))) {
      throw StateError(
        l10n(
          'الموافقة لا تطابق العملية الحالية',
          'Approval does not match the current operation',
        ),
      );
    }

    if (grant != null && grant.consumedAtMillis != null) {
      if (!allowSaleReplay ||
          grant.consumedTransactionId != request.transactionId ||
          !await _saleExists(request.transactionId, context)) {
        throw StateError(
          l10n(
            'تم استخدام هذه الموافقة بالفعل',
            'This approval has already been used',
          ),
        );
      }
      _requireSession(context);
      return true;
    }

    final requirement = await _requirement(request, context, terms);
    _requireSession(context);
    if (grant == null) {
      if (requirement != null) throw requirement;
      return false;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (requirement == null ||
        grant.policyRevision != requirement.policyRevision ||
        now < grant.createdAtMillis ||
        now >= grant.expiresAtMillis) {
      throw StateError(
        l10n(
          'انتهت صلاحية الموافقة أو تغيّرت شروط العملية',
          'Approval expired or operation terms changed',
        ),
      );
    }
    final reviewer = await _roleOf(grant.approverId, context);
    _requireReviewer(reviewer, grant.approverId, requirement);
    final claimed =
        await (_db.update(_db.postingApprovals)..where(
              (row) =>
                  row.id.equals(grant.id) &
                  row.consumedAtMillis.isNull() &
                  row.consumedTransactionId.isNull() &
                  row.expiresAtMillis.isBiggerThanValue(now),
            ))
            .write(
              PostingApprovalsCompanion(
                consumedAtMillis: Value(now),
                consumedTransactionId: Value(request.transactionId),
              ),
            );
    if (claimed != 1) {
      throw StateError(
        l10n(
          'تعذّر استخدام الموافقة على هذه العملية',
          'Unable to consume approval for this operation',
        ),
      );
    }
    if (grant.emergencyReason != null) {
      await _recordEmergency(grant, DateTime.fromMillisecondsSinceEpoch(now));
    }
    _requireSession(context);
    return false;
  }

  Future<String> approve(
    PostingApprovalRequired review, {
    required String pin,
    String? reason,
  }) async {
    final request = review.request;
    final context = review.context;
    final terms = _validate(request, context);
    final note = reason?.trim();
    if (request.approvalId != null ||
        (review.emergency && (note == null || note.isEmpty))) {
      throw StateError(
        l10n(
          'اذكر سبب الموافقة الطارئة',
          'Provide a reason for the emergency approval',
        ),
      );
    }
    // Keep failed PIN attempts committed independently of the approval transaction.
    final approver = await _auth.verifyOverridePin(
      merchantId: context.merchantId,
      pin: pin,
      minimumRole: review.requiredRole,
    );
    if (approver == null) {
      throw StateError(
        l10n('تعذّر التحقق من رمز المسؤول', 'Unable to verify supervisor PIN'),
      );
    }

    return _db.transaction(() async {
      _requireSession(context);
      final current = await _requirement(request, context, terms);
      if (current == null ||
          current.policyRevision != review.policyRevision ||
          current.requiredRole != review.requiredRole ||
          current.emergency != review.emergency ||
          await _documentExists(request, context)) {
        throw StateError(
          l10n(
            'تغيّرت العملية أو شروطها. اطلب موافقة جديدة.',
            'Operation or its terms changed. Request a new approval.',
          ),
        );
      }
      final reviewer = await _roleOf(approver.id, context);
      _requireReviewer(reviewer, approver.id, current);
      final id = const Uuid().v4();
      final now = DateTime.now();
      final emergency = current.emergency && reviewer == UserRole.manager;
      await _db
          .into(_db.postingApprovals)
          .insert(
            PostingApprovalsCompanion.insert(
              id: id,
              merchantId: context.merchantId,
              branchId: context.branchId,
              deviceId: context.deviceId,
              actorId: context.actorId,
              sessionId: context.sessionId,
              approverId: approver.id,
              action: request.action,
              documentId: request.transactionId,
              documentRevision: terms.documentRevision,
              payloadHash: request.payloadHash,
              amountMinor: terms.amountMinor,
              currency: terms.currency,
              policyRevision: current.policyRevision,
              createdAtMillis: now.millisecondsSinceEpoch,
              expiresAtMillis: now.add(_lifetime).millisecondsSinceEpoch,
              emergencyReason: Value(emergency ? note : null),
            ),
          );
      await _db
          .into(_db.approvalRequests)
          .insert(
            ApprovalRequestsCompanion.insert(
              id: id,
              merchantId: context.merchantId,
              branchId: context.branchId,
              requestedByUserId: context.actorId,
              approvedByUserId: Value(approver.id),
              actionType: switch (terms) {
                ShiftCloseApprovalTerms() => 'shiftVariance',
                ExpenseApprovalTerms() => 'expense',
                ReturnApprovalTerms()
                    when isInvoicePriceCreditAction(request.action) =>
                  'priceOverride',
                ReturnApprovalTerms() =>
                  _isVoid(request.action) ? 'cancellation' : 'refund',
                CheckoutApprovalTerms(:final discountMinor)
                    when discountMinor > 0 =>
                  'discount',
                _ => 'priceOverride',
              },
              targetEntityId: request.transactionId,
              targetEntityDescription: switch (terms) {
                ShiftCloseApprovalTerms() => l10n(
                  'إقفال الوردية',
                  'Shift Close',
                ),
                ExpenseApprovalTerms() => terms.categoryName,
                ReturnApprovalTerms() => terms.description,
                _ => l10n('فاتورة نقطة بيع', 'POS Invoice'),
              },
              requestedValue: terms.amountMinor.toString(),
              policyLimit: current.requiredRole.localizedName(
                AppLocaleState.isEnglish,
              ),
              status: emergency ? 'emergencyOverride' : 'approvedLocally',
              reason: Value(note),
              createdAt: Value(now),
              resolvedAt: Value(now),
            ),
          );
      _requireSession(context);
      return id;
    });
  }

  /// Creates a local one-time posting grant backed by a consumed remote owner
  /// approval verified by the server gateway.
  Future<String> grantFromRemoteApproval(
    PostingApprovalRequired review, {
    required String decisionId,
  }) async {
    final request = review.request;
    final context = review.context;
    final terms = _validate(request, context);
    return _db.transaction(() async {
      _requireSession(context);
      final current = await _requirement(request, context, terms);
      if (current == null ||
          current.policyRevision != review.policyRevision ||
          current.requiredRole != review.requiredRole ||
          await _documentExists(request, context)) {
        throw StateError(
          l10n(
            'تغيّرت العملية أو شروطها. اطلب موافقة جديدة.',
            'Operation or its terms changed. Request a new approval.',
          ),
        );
      }
      final row = await (_db.select(
        _db.approvalRequests,
      )..where((r) => r.id.equals(decisionId))).getSingleOrNull();
      if (row == null ||
          row.merchantId != context.merchantId ||
          row.branchId != context.branchId ||
          row.status != 'consumed' ||
          row.transactionId != request.transactionId ||
          row.payloadHash != request.payloadHash ||
          row.policyVersion != review.policyRevision ||
          row.reviewerDeviceId == null ||
          row.reviewerDeviceId!.isEmpty) {
        throw StateError(
          l10n(
            'الموافقة عن بُعد غير صالحة أو لا تطابق العملية الحالية',
            'Remote approval is invalid or does not match this operation',
          ),
        );
      }

      String? resolvedApproverId;
      final remoteApproverId = row.approvedByUserId;
      if (remoteApproverId != null &&
          await _roleOf(remoteApproverId, context) == UserRole.owner) {
        resolvedApproverId = remoteApproverId;
      } else {
        final localOwner =
            await (_db.select(_db.users)
                  ..where(
                    (u) =>
                        u.merchantId.equals(context.merchantId) &
                        u.branchId.equals(context.branchId) &
                        u.role.equals(UserRole.owner.name) &
                        u.isActive.equals(true),
                  )
                  ..limit(1))
                .getSingleOrNull();
        resolvedApproverId = localOwner?.id;
      }
      if (resolvedApproverId == null) {
        throw StateError(
          l10n(
            'لا يوجد حساب مالك نشط لربط الموافقة في هذا الفرع',
            'No active owner account found to bind this approval in the branch',
          ),
        );
      }
      _requireReviewer(UserRole.owner, resolvedApproverId, current);

      final now = DateTime.now();
      await _db
          .into(_db.postingApprovals)
          .insert(
            PostingApprovalsCompanion.insert(
              id: decisionId,
              merchantId: context.merchantId,
              branchId: context.branchId,
              deviceId: context.deviceId,
              actorId: context.actorId,
              sessionId: context.sessionId,
              approverId: resolvedApproverId,
              action: request.action,
              documentId: request.transactionId,
              documentRevision: terms.documentRevision,
              payloadHash: request.payloadHash,
              amountMinor: terms.amountMinor,
              currency: terms.currency,
              policyRevision: current.policyRevision,
              createdAtMillis: now.millisecondsSinceEpoch,
              expiresAtMillis: now.add(_lifetime).millisecondsSinceEpoch,
              emergencyReason: const Value(null),
            ),
          );
      _requireSession(context);
      return decisionId;
    });
  }

  PostingApprovalTerms _validate(
    PostingRequest request,
    PostingContext context,
  ) {
    _requireSession(context);
    final terms = switch (request.action) {
      saleCheckoutAction => request.checkoutTerms,
      expenseRecordAction => request.expenseTerms,
      shiftCloseAction => request.shiftCloseTerms,
      saleReturnAction ||
      purchaseReturnAction ||
      saleExchangeAction ||
      saleVoidAction ||
      purchaseVoidAction ||
      salePriceCreditAction ||
      purchasePriceCreditAction => request.returnTerms,
      _ => null,
    };
    if (request.transactionId.isEmpty ||
        request.payloadHash.isEmpty ||
        terms == null ||
        terms.amountMinor < 0 ||
        (terms is CheckoutApprovalTerms &&
            (!terms.amountsValid ||
                terms.discountMinor < 0 ||
                terms.catalogGrossMinor < 0)) ||
        (terms is ExpenseApprovalTerms && terms.amountMinor == 0) ||
        (isInvoicePriceCreditAction(request.action) &&
            terms.amountMinor == 0) ||
        terms.currency.isEmpty ||
        terms.documentRevision.isEmpty ||
        (request.merchantId != null &&
            request.merchantId != context.merchantId) ||
        (request.branchId != null && request.branchId != context.branchId) ||
        (request.sessionId != null && request.sessionId != context.sessionId)) {
      throw StateError(
        l10n(
          'بيانات العملية غير صالحة للتحقق من الموافقة',
          'Operation data is invalid for approval verification',
        ),
      );
    }
    return terms;
  }

  Future<PostingApprovalRequired?> _requirement(
    PostingRequest request,
    PostingContext context,
    PostingApprovalTerms terms,
  ) async {
    final role = await _roleOf(context.actorId, context);
    if (terms is ShiftCloseApprovalTerms) {
      return _shiftRequirement(request, context, terms, role);
    }
    if (terms is ExpenseApprovalTerms) {
      return _expenseRequirement(request, context, terms, role);
    }
    if (terms is ReturnApprovalTerms) {
      return _returnRequirement(request, context, terms, role);
    }
    return _checkoutRequirement(
      request,
      context,
      terms as CheckoutApprovalTerms,
      role,
    );
  }

  Future<PostingApprovalRequired?> _shiftRequirement(
    PostingRequest request,
    PostingContext context,
    ShiftCloseApprovalTerms terms,
    UserRole? role,
  ) async {
    if (role == UserRole.owner) return null;
    if (role == null || role == UserRole.viewer) {
      throw StateError(
        l10n(
          'لا يملك الموظف صلاحية إقفال الوردية',
          'Staff member does not have permission to close the shift',
        ),
      );
    }
    final actor = await _policies.getEffectivePolicyForUser(
      merchantId: context.merchantId,
      userId: context.actorId,
      role: role,
    );
    if (terms.currency != actor.maxShiftVariance.currency.code) {
      throw StateError(
        l10n(
          'عملة الوردية لا تطابق السياسة',
          'Shift currency does not match the policy',
        ),
      );
    }
    if (terms.amountMinor <= actor.maxShiftVariance.minorUnits) return null;
    final manager = role == UserRole.cashier
        ? await _policies.getPolicyForRole(
            merchantId: context.merchantId,
            role: UserRole.manager,
          )
        : null;
    final reviewer =
        manager != null &&
            manager.maxShiftVariance.currency.code == terms.currency &&
            terms.amountMinor <= manager.maxShiftVariance.minorUnits
        ? UserRole.manager
        : UserRole.owner;
    return PostingApprovalRequired(
      l10n(
        'يتطلب فرق الوردية موافقة المسؤول',
        'Shift variance requires supervisor approval',
      ),
      request: request,
      context: context,
      requiredRole: reviewer,
      policyRevision: _hash([
        'shift-variance-v1',
        actor.id,
        actor.revision,
        actor.maxShiftVariance.minorUnits,
        actor.maxShiftVariance.currency.code,
        if (manager != null) ...[
          manager.id,
          manager.revision,
          manager.maxShiftVariance.minorUnits,
          manager.maxShiftVariance.currency.code,
        ],
      ]),
    );
  }

  bool _isVoid(String action) =>
      action == saleVoidAction || action == purchaseVoidAction;

  Future<PostingApprovalRequired?> _returnRequirement(
    PostingRequest request,
    PostingContext context,
    ReturnApprovalTerms terms,
    UserRole? role,
  ) async {
    if (role == UserRole.owner) return null;
    if (isInvoicePriceCreditAction(request.action)) {
      if (role != UserRole.manager) {
        throw StateError(
          l10n(
            'لا يملك الموظف صلاحية تصحيح سعر الفاتورة',
            'Staff member does not have permission to adjust invoice price',
          ),
        );
      }
      return PostingApprovalRequired(
        l10n(
          'تخفيض سعر الفاتورة يحتاج موافقة المالك',
          'Invoice price reduction requires owner approval',
        ),
        request: request,
        context: context,
        requiredRole: UserRole.owner,
        policyRevision: request.action == salePriceCreditAction
            ? 'sale-price-credit-owner-v1'
            : 'purchase-price-credit-owner-v1',
      );
    }
    if (role == null ||
        role == UserRole.viewer ||
        (role == UserRole.accountant && request.action == saleExchangeAction)) {
      throw StateError(
        l10n(
          'لا يملك الموظف صلاحية تنفيذ هذه العملية',
          'Staff member does not have permission to perform this operation',
        ),
      );
    }
    final cancelling = _isVoid(request.action);
    bool allows(PolicyLimit policy) =>
        terms.currency == policy.maxRefundAmount.currency.code &&
        terms.amountMinor <= policy.maxRefundAmount.minorUnits &&
        (!cancelling || policy.canCancelInvoice);
    final actor = await _policies.getEffectivePolicyForUser(
      merchantId: context.merchantId,
      userId: context.actorId,
      role: role,
    );
    if (terms.currency != actor.maxRefundAmount.currency.code) {
      throw StateError(
        l10n(
          'عملة العملية لا تطابق سياسة رد المبالغ',
          'Operation currency does not match the refund policy',
        ),
      );
    }
    if (allows(actor)) return null;
    final manager = role == UserRole.cashier
        ? await _policies.getPolicyForRole(
            merchantId: context.merchantId,
            role: UserRole.manager,
          )
        : null;
    final reviewer = manager != null && allows(manager)
        ? UserRole.manager
        : UserRole.owner;
    final reviewerName = reviewer.localizedName(AppLocaleState.isEnglish);
    return PostingApprovalRequired(
      l10n(
        'تتطلب هذه العملية موافقة $reviewerName',
        'This operation requires $reviewerName approval',
      ),
      request: request,
      context: context,
      requiredRole: reviewer,
      policyRevision: _hash([
        'return-policy-v1',
        request.action,
        _refundPolicySnapshot(actor),
        if (manager != null) _refundPolicySnapshot(manager),
        terms.shiftId,
      ]),
    );
  }

  List<Object?> _refundPolicySnapshot(PolicyLimit policy) => [
    policy.id,
    policy.role.name,
    policy.revision,
    policy.maxRefundAmount.minorUnits,
    policy.maxRefundAmount.currency.code,
    policy.canCancelInvoice,
  ];

  Future<PostingApprovalRequired?> _expenseRequirement(
    PostingRequest request,
    PostingContext context,
    ExpenseApprovalTerms terms,
    UserRole? role,
  ) async {
    if (role == UserRole.owner) return null;
    if (role == null || role == UserRole.viewer) {
      throw StateError(
        l10n(
          'لا يملك الموظف صلاحية تسجيل مصروف',
          'Staff member does not have permission to record an expense',
        ),
      );
    }
    final actorPolicy = await _policies.getEffectivePolicyForUser(
      merchantId: context.merchantId,
      userId: context.actorId,
      role: role,
    );
    if (terms.currency != actorPolicy.maxExpenseAmount.currency.code) {
      throw StateError(
        l10n(
          'عملة المصروف لا تطابق سياسة الصرف',
          'Expense currency does not match the expense policy',
        ),
      );
    }
    if (terms.amountMinor <= actorPolicy.maxExpenseAmount.minorUnits) {
      return null;
    }
    final managerPolicy = role == UserRole.cashier
        ? await _policies.getPolicyForRole(
            merchantId: context.merchantId,
            role: UserRole.manager,
          )
        : null;
    final requiredRole =
        managerPolicy != null &&
            terms.amountMinor <= managerPolicy.maxExpenseAmount.minorUnits
        ? UserRole.manager
        : UserRole.owner;
    final requiredRoleName = requiredRole.localizedName(
      AppLocaleState.isEnglish,
    );
    return PostingApprovalRequired(
      l10n(
        'يتطلب هذا المصروف موافقة $requiredRoleName',
        'This expense requires $requiredRoleName approval',
      ),
      request: request,
      context: context,
      requiredRole: requiredRole,
      policyRevision: _hash([
        'expense-policy-v1',
        _expensePolicySnapshot(actorPolicy),
        if (managerPolicy != null) _expensePolicySnapshot(managerPolicy),
        terms.shiftId,
      ]),
    );
  }

  List<Object?> _expensePolicySnapshot(PolicyLimit policy) => [
    policy.id,
    policy.role.name,
    policy.revision,
    policy.maxExpenseAmount.minorUnits,
  ];

  Future<CheckoutApprovalRequired?> _checkoutRequirement(
    PostingRequest request,
    PostingContext context,
    CheckoutApprovalTerms terms,
    UserRole? role,
  ) async {
    if (!terms.catalogPricesKnown) {
      throw StateError(
        l10n(
          'تعذّر التحقق من سعر الصنف في دليل الفرع',
          'Unable to verify item price in branch catalog',
        ),
      );
    }
    if (role == UserRole.owner) return null;
    if (role != UserRole.cashier && role != UserRole.manager) {
      throw StateError(
        l10n(
          'لا يملك الموظف صلاحية البيع',
          'Staff member does not have permission to sell',
        ),
      );
    }
    // A normal catalog sale does not need to read commercial limits.
    if (!terms.priceChanged && terms.discountMinor == 0) return null;
    final actorPolicy = await _policies.getEffectivePolicyForUser(
      merchantId: context.merchantId,
      userId: context.actorId,
      role: role!,
    );
    if (_within(terms, actorPolicy) &&
        (!terms.priceChanged || actorPolicy.canEditPrice)) {
      return null;
    }

    final manager = role == UserRole.cashier
        ? await _policies.getPolicyForRole(
            merchantId: context.merchantId,
            role: UserRole.manager,
          )
        : actorPolicy;
    final managerCanEdit = !terms.priceChanged || manager.canEditPrice;
    final managerCanApprove =
        role == UserRole.cashier && managerCanEdit && _within(terms, manager);
    final emergency =
        role == UserRole.cashier &&
        managerCanEdit &&
        !managerCanApprove &&
        manager.updatedAt != null &&
        manager.emergencyManagerCapPercent > 0 &&
        _within(terms, manager, cap: manager.emergencyManagerCapPercent);
    return CheckoutApprovalRequired(
      request: request,
      context: context,
      requiredRole: managerCanApprove || emergency
          ? UserRole.manager
          : UserRole.owner,
      policyRevision: _hash([
        'checkout-policy-v1',
        _policySnapshot(actorPolicy),
        _policySnapshot(manager),
        terms.catalogGrossMinor,
        terms.discountMinor,
        terms.priceChanged,
      ]),
      emergency: emergency,
    );
  }

  bool _within(CheckoutApprovalTerms terms, PolicyLimit policy, {int? cap}) =>
      BigInt.from(terms.discountMinor) * BigInt.from(100) <=
      BigInt.from(terms.catalogGrossMinor) *
          BigInt.from((cap ?? policy.maxDiscountPercent).clamp(0, 100));

  List<Object?> _policySnapshot(PolicyLimit policy) => [
    policy.id,
    policy.role.name,
    policy.revision,
    policy.maxDiscountPercent,
    policy.canEditPrice,
    policy.emergencyManagerCapPercent,
    policy.updatedAt?.millisecondsSinceEpoch,
  ];

  Future<UserRole?> _roleOf(String id, PostingContext context) async {
    final user =
        await (_db.select(_db.users)..where(
              (row) =>
                  row.id.equals(id) &
                  row.merchantId.equals(context.merchantId) &
                  row.branchId.equals(context.branchId) &
                  row.isActive.equals(true),
            ))
            .getSingleOrNull();
    return UserRole.values.where((role) => role.name == user?.role).firstOrNull;
  }

  void _requireReviewer(
    UserRole? reviewer,
    String id,
    PostingApprovalRequired requirement,
  ) {
    if (id == requirement.context.actorId ||
        reviewer == null ||
        !reviewer.hasEqualOrGreaterAuthorityThan(requirement.requiredRole)) {
      throw StateError(
        l10n(
          'المسؤول غير مصرح له بمراجعة هذه العملية',
          'Supervisor is not authorized to review this operation',
        ),
      );
    }
  }

  void _requireSession(PostingContext context) {
    final session = _auth.activeSession;
    if (session == null ||
        session.id != context.sessionId ||
        session.userId != context.actorId ||
        session.deviceId != context.deviceId ||
        session.merchantId != context.merchantId ||
        session.branchId != context.branchId) {
      throw StateError(
        l10n(
          'تغيّرت جلسة الموظف أثناء اعتماد العملية',
          'Staff session changed during operation approval',
        ),
      );
    }
  }

  Future<PostingApprovalRow?> _findGrant(String id) => (_db.select(
    _db.postingApprovals,
  )..where((row) => row.id.equals(id))).getSingleOrNull();

  Future<bool> _documentExists(
    PostingRequest request,
    PostingContext context,
  ) async {
    if (request.action == shiftCloseAction) {
      final shift =
          await (_db.select(_db.cashShifts)..where(
                (row) =>
                    row.id.equals(request.transactionId) &
                    row.merchantId.equals(context.merchantId) &
                    row.branchId.equals(context.branchId),
              ))
              .getSingleOrNull();
      return shift == null || shift.status != 'close_pending_approval';
    }
    if (request.action == saleCheckoutAction) {
      return _saleExists(request.transactionId, context);
    }
    if (request.returnTerms != null) {
      return await (_db.select(_db.postingReceipts)..where(
                (row) =>
                    row.transactionId.equals(request.transactionId) &
                    row.merchantId.equals(context.merchantId),
              ))
              .getSingleOrNull() !=
          null;
    }
    return await (_db.select(_db.expenses)..where(
              (row) =>
                  row.id.equals(request.transactionId) &
                  row.merchantId.equals(context.merchantId) &
                  row.branchId.equals(context.branchId),
            ))
            .getSingleOrNull() !=
        null;
  }

  Future<bool> _saleExists(String id, PostingContext context) async =>
      await (_db.select(_db.sales)..where(
            (row) =>
                row.id.equals(id) &
                row.merchantId.equals(context.merchantId) &
                row.branchId.equals(context.branchId) &
                row.cashierId.equals(context.actorId) &
                row.deviceId.equals(context.deviceId),
          ))
          .getSingleOrNull() !=
      null;

  bool _matches(
    PostingApprovalRow grant,
    PostingRequest request,
    PostingContext context,
    PostingApprovalTerms terms,
  ) =>
      grant.merchantId == context.merchantId &&
      grant.branchId == context.branchId &&
      grant.deviceId == context.deviceId &&
      grant.actorId == context.actorId &&
      grant.sessionId == context.sessionId &&
      grant.action == request.action &&
      grant.documentId == request.transactionId &&
      grant.documentRevision == terms.documentRevision &&
      grant.amountMinor == terms.amountMinor &&
      grant.currency == terms.currency &&
      grant.payloadHash == request.payloadHash;

  String _hash(Object value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();

  Future<void> _recordEmergency(
    PostingApprovalRow grant,
    DateTime consumedAt,
  ) async {
    await _db
        .into(_db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            id: const Uuid().v4(),
            merchantId: grant.merchantId,
            branchId: Value(grant.branchId),
            entityType: 'approval_request',
            entityId: grant.id,
            operation: 'insert',
            payload: jsonEncode({
              'id': grant.id,
              'status': 'emergencyOverride',
              'saleId': grant.documentId,
              'requestedByUserId': grant.actorId,
              'approvedByUserId': grant.approverId,
              'reason': grant.emergencyReason,
              'consumedAt': consumedAt.toUtc().toIso8601String(),
            }),
            createdAt: consumedAt,
          ),
        );
  }
}
