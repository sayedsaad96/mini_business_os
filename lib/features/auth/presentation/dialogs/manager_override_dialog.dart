import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../owner/domain/repositories/owner_remote_repository.dart';
import '../../../sync/domain/repositories/sync_repository.dart';
import '../../data/services/local_posting_approvals.dart';
import '../../domain/models/approval_action.dart';
import '../../domain/models/checkout_approval_required.dart';
import '../../domain/models/pin_temporarily_blocked.dart';
import '../../domain/models/posting_approval_required.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/approval_repository.dart';
import '../../domain/services/staff_auth_service.dart';
import '../pin_cooldown_message.dart';

class ManagerOverrideDialog extends StatefulWidget {
  final String merchantId;
  final String branchId;
  final String requestedByUserId;
  final ApprovalAction action;
  final String policyLimitDescription;
  final UserRole requiredRole;
  final bool isEmergencyCapApplicable;
  final PostingApprovalRequired? postingApproval;

  const ManagerOverrideDialog({
    super.key,
    required this.merchantId,
    required this.branchId,
    required this.requestedByUserId,
    required this.action,
    required this.policyLimitDescription,
    required this.requiredRole,
    this.isEmergencyCapApplicable = false,
    this.postingApproval,
  });

  factory ManagerOverrideDialog.forCheckout(CheckoutApprovalRequired review) {
    final terms = review.request.checkoutTerms!;
    final isEn = AppLocaleState.isEnglish;
    final roleName = review.requiredRole.localizedName(isEn);
    return ManagerOverrideDialog(
      merchantId: review.context.merchantId,
      branchId: review.context.branchId,
      requestedByUserId: review.context.actorId,
      action: ApprovalAction(
        type: terms.discountMinor > 0
            ? ApprovalActionType.discount
            : ApprovalActionType.priceOverride,
        targetEntityId: review.request.transactionId,
        targetEntityDescription: l10n('فاتورة نقطة البيع', 'POS Invoice'),
        requestedAmount: Money(terms.discountMinor),
      ),
      policyLimitDescription: l10n('اعتماد $roleName', '$roleName approval'),
      requiredRole: review.requiredRole,
      isEmergencyCapApplicable: review.emergency,
      postingApproval: review,
    );
  }

  factory ManagerOverrideDialog.forExpense(PostingApprovalRequired review) {
    final terms = review.request.expenseTerms!;
    final isEn = AppLocaleState.isEnglish;
    final roleName = review.requiredRole.localizedName(isEn);
    return ManagerOverrideDialog(
      merchantId: review.context.merchantId,
      branchId: review.context.branchId,
      requestedByUserId: review.context.actorId,
      action: ApprovalAction(
        type: ApprovalActionType.expense,
        targetEntityId: review.request.transactionId,
        targetEntityDescription: terms.categoryName,
        requestedAmount: Money(terms.amountMinor),
      ),
      policyLimitDescription: l10n('اعتماد $roleName', '$roleName approval'),
      requiredRole: review.requiredRole,
      postingApproval: review,
    );
  }

  factory ManagerOverrideDialog.forShift(PostingApprovalRequired review) {
    final terms = review.request.shiftCloseTerms!;
    return ManagerOverrideDialog(
      merchantId: review.context.merchantId,
      branchId: review.context.branchId,
      requestedByUserId: review.context.actorId,
      action: ApprovalAction(
        type: ApprovalActionType.shiftVariance,
        targetEntityId: review.request.transactionId,
        targetEntityDescription: l10n('إقفال الوردية', 'Shift Close'),
        requestedAmount: Money(terms.amountMinor),
      ),
      policyLimitDescription: l10n('اعتماد المسؤول', 'Supervisor approval'),
      requiredRole: review.requiredRole,
      postingApproval: review,
    );
  }

  factory ManagerOverrideDialog.forReturn(PostingApprovalRequired review) {
    final terms = review.request.returnTerms!;
    final voiding =
        review.request.action == saleVoidAction ||
        review.request.action == purchaseVoidAction;
    final isEn = AppLocaleState.isEnglish;
    final roleName = review.requiredRole.localizedName(isEn);
    return ManagerOverrideDialog(
      merchantId: review.context.merchantId,
      branchId: review.context.branchId,
      requestedByUserId: review.context.actorId,
      action: ApprovalAction(
        type: isInvoicePriceCreditAction(review.request.action)
            ? ApprovalActionType.priceOverride
            : (voiding
                  ? ApprovalActionType.cancellation
                  : ApprovalActionType.refund),
        targetEntityId: review.request.transactionId,
        targetEntityDescription: terms.description,
        requestedAmount: Money(terms.amountMinor),
      ),
      policyLimitDescription: l10n('اعتماد $roleName', '$roleName approval'),
      requiredRole: review.requiredRole,
      postingApproval: review,
    );
  }

  @override
  State<ManagerOverrideDialog> createState() => _ManagerOverrideDialogState();
}

class _ManagerOverrideDialogState extends State<ManagerOverrideDialog> {
  final _reasonController = TextEditingController();
  final _reasonFocusNode = FocusNode();
  String _enteredPin = '';
  String? _errorMessage;
  bool _isVerifying = false;
  bool _remoteAvailable = false;
  bool _remoteWaiting = false;
  bool _remoteSending = false;
  String? _remoteDecisionId;
  DateTime? _remoteExpiresAt;
  Timer? _remoteTimer;
  bool _pollInFlight = false;

  @override
  void initState() {
    super.initState();
    _checkRemoteAvailability();
  }

  Future<void> _checkRemoteAvailability() async {
    if (widget.postingApproval == null ||
        !getIt.isRegistered<OwnerRemoteRepository>() ||
        !getIt.isRegistered<SyncRepository>()) {
      return;
    }
    try {
      final available = await getIt<OwnerRemoteRepository>()
          .checkRemoteApprovalAvailable();
      if (mounted && available) {
        setState(() => _remoteAvailable = true);
      }
    } catch (_) {
      // Keep local PIN override available when cloud check fails.
    }
  }

  String _remoteActionType(ApprovalActionType type) => switch (type) {
    ApprovalActionType.discount => 'discount',
    ApprovalActionType.priceOverride ||
    ApprovalActionType.belowMinPrice => 'priceOverride',
    ApprovalActionType.refund => 'refund',
    ApprovalActionType.cancellation => 'cancellation',
    ApprovalActionType.expense => 'expense',
    ApprovalActionType.shiftVariance => 'shiftVariance',
  };

  int _remoteRequestedValue(PostingApprovalRequired review) {
    final terms = review.request.checkoutTerms;
    if (terms != null) {
      return terms.discountMinor > 0 ? terms.discountMinor : terms.amountMinor;
    }
    return review.request.expenseTerms?.amountMinor ??
        review.request.shiftCloseTerms?.amountMinor ??
        review.request.returnTerms?.amountMinor ??
        0;
  }

  Future<void> _sendRemoteApprovalRequest() async {
    final review = widget.postingApproval;
    if (review == null || _remoteSending || _remoteWaiting) return;
    setState(() {
      _remoteSending = true;
      _errorMessage = null;
    });
    final isEn = context.isEnglish;
    final auth = getIt<StaffAuthService>();
    final session = auth.activeSession;
    final validOperator =
        session != null &&
        session.merchantId == widget.merchantId &&
        session.branchId == widget.branchId &&
        session.userId == widget.requestedByUserId;
    if (!validOperator) {
      setState(() {
        _remoteSending = false;
        _errorMessage = context.tr(
          'جلسة الموظف غير متاحة للموافقة',
          'Staff session is unavailable for approval',
        );
      });
      return;
    }
    try {
      final extraNote = _reasonController.text.trim();
      final formattedVal = widget.action.localizedFormattedValue(isEn);
      final description = [
        widget.action.targetEntityDescription,
        if (formattedVal.isNotEmpty) formattedVal,
        if (extraNote.isNotEmpty) extraNote,
      ].join(' — ');
      final expiresAt = DateTime.now().toUtc().add(const Duration(minutes: 5));
      final created = await getIt<OwnerRemoteRepository>().createDecisionRequest(
        merchantId: review.context.merchantId,
        branchId: review.context.branchId,
        actionType: _remoteActionType(widget.action.type),
        targetEntityId: review.request.transactionId,
        targetDescription: description,
        requestedValue: _remoteRequestedValue(review),
        policyLimit: 0,
        transactionId: review.request.transactionId,
        payloadHash: review.request.payloadHash,
        policyVersion: review.policyRevision,
        expiresAt: expiresAt,
      );
      if (!mounted) return;
      _remoteTimer?.cancel();
      setState(() {
        _remoteSending = false;
        _remoteWaiting = true;
        _remoteDecisionId = created.id;
        _remoteExpiresAt = created.expiresAt ?? expiresAt;
      });
      _remoteTimer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(_pollRemoteDecision()),
      );
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _remoteSending = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _remoteSending = false;
        _errorMessage = context.tr(
          'تعذر إرسال الطلب لموبايل المالك. يمكنك استخدام رمز PIN المحلي.',
          'Unable to send request to owner mobile. You can use the local PIN instead.',
        );
      });
    }
  }

  Future<void> _pollRemoteDecision() async {
    final review = widget.postingApproval;
    final decisionId = _remoteDecisionId;
    if (_pollInFlight ||
        !mounted ||
        !_remoteWaiting ||
        review == null ||
        decisionId == null) {
      return;
    }
    _pollInFlight = true;
    try {
      final expiresAt = _remoteExpiresAt;
      if (expiresAt != null && !expiresAt.isAfter(DateTime.now().toUtc())) {
        _stopRemoteWaiting(
          context.tr(
            'انتهت مهلة انتظار موافقة المالك',
            'Timed out waiting for owner approval',
          ),
        );
        return;
      }
      await getIt<SyncRepository>().syncAll(
        merchantId: review.context.merchantId,
        branchId: review.context.branchId,
      );
      if (!mounted || !_remoteWaiting) return;
      final db = getIt<AppDatabase>();
      final row = await (db.select(
        db.approvalRequests,
      )..where((r) => r.id.equals(decisionId))).getSingleOrNull();
      if (!mounted || !_remoteWaiting || row == null) return;

      if (row.status == 'approved') {
        _remoteTimer?.cancel();
        _remoteTimer = null;
        final auth = getIt<StaffAuthService>();
        final session = auth.activeSession;
        if (session == null ||
            session.id != review.context.sessionId ||
            session.userId != review.context.actorId) {
          _stopRemoteWaiting(
            context.tr(
              'تغيّرت جلسة الموظف أثناء الموافقة',
              'Staff session changed during approval',
            ),
          );
          return;
        }
        await getIt<OwnerRemoteRepository>().consumeDecision(
          merchantId: review.context.merchantId,
          branchId: review.context.branchId,
          decisionId: decisionId,
          transactionId: review.request.transactionId,
          payloadHash: review.request.payloadHash,
          policyVersion: review.policyRevision,
        );
        final approvalId = await getIt<LocalPostingApprovals>()
            .grantFromRemoteApproval(review, decisionId: decisionId);
        if (!mounted) return;
        if (!identical(auth.activeSession, session)) {
          _stopRemoteWaiting(
            context.tr(
              'تغيّرت جلسة الموظف أثناء الموافقة',
              'Staff session changed during approval',
            ),
          );
          return;
        }
        Navigator.pop(context, approvalId);
      } else if (row.status == 'rejected') {
        final reason = row.reason?.trim();
        _stopRemoteWaiting(
          reason != null && reason.isNotEmpty
              ? context.tr(
                  'تم رفض الطلب من المالك: $reason',
                  'Request rejected by owner: $reason',
                )
              : context.tr(
                  'تم رفض الطلب من المالك',
                  'Request rejected by owner',
                ),
        );
      } else if (row.status == 'expired' || row.status == 'cancelled') {
        _stopRemoteWaiting(
          context.tr(
            'انتهت صلاحية طلب الموافقة أو تم إلغاؤه',
            'Approval request expired or was cancelled',
          ),
        );
      }
    } on StateError catch (error) {
      if (mounted) {
        _stopRemoteWaiting(error.message);
      }
    } catch (_) {
      // Transient sync errors keep waiting until the next poll or timeout.
    } finally {
      _pollInFlight = false;
    }
  }

  void _stopRemoteWaiting(String? errorMessage) {
    _remoteTimer?.cancel();
    _remoteTimer = null;
    if (!mounted) return;
    setState(() {
      _remoteWaiting = false;
      _remoteSending = false;
      _remoteDecisionId = null;
      _remoteExpiresAt = null;
      _errorMessage = errorMessage;
    });
  }

  String? _digitFromKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) return '0';
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) return '1';
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) return '2';
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) return '3';
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) return '4';
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) return '5';
    if (key == LogicalKeyboardKey.digit6 || key == LogicalKeyboardKey.numpad6) return '6';
    if (key == LogicalKeyboardKey.digit7 || key == LogicalKeyboardKey.numpad7) return '7';
    if (key == LogicalKeyboardKey.digit8 || key == LogicalKeyboardKey.numpad8) return '8';
    if (key == LogicalKeyboardKey.digit9 || key == LogicalKeyboardKey.numpad9) return '9';
    return null;
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.pop(context, widget.postingApproval == null ? false : null);
      return KeyEventResult.handled;
    }
    if (_reasonFocusNode.hasFocus || _isVerifying) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _onBackspace();
      return KeyEventResult.handled;
    }
    final digit = _digitFromKey(event.logicalKey);
    if (digit != null) {
      _onKeyTap(digit);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onKeyTap(String digit) {
    if (_enteredPin.length < 4) {
      setState(() {
        _enteredPin += digit;
        _errorMessage = null;
      });

      if (_enteredPin.length == 4) {
        _submitApproval();
      }
    }
  }

  void _onBackspace() {
    if (_enteredPin.isNotEmpty) {
      setState(() {
        _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
        _errorMessage = null;
      });
    }
  }

  Future<void> _submitApproval() async {
    if (_isVerifying) return;
    setState(() => _isVerifying = true);
    final isEn = context.isEnglish;
    final auth = getIt<StaffAuthService>();
    final session = auth.activeSession;
    final validOperator =
        session != null &&
        session.merchantId == widget.merchantId &&
        session.branchId == widget.branchId &&
        session.userId == widget.requestedByUserId;
    if (!validOperator) {
      _showPinError(
        context.tr(
          'جلسة الموظف غير متاحة للموافقة',
          'Staff session is unavailable for approval',
        ),
      );
      return;
    }

    try {
      final review = widget.postingApproval;
      if (review != null) {
        final approvalId = await getIt<LocalPostingApprovals>().approve(
          review,
          pin: _enteredPin,
          reason: _reasonController.text,
        );
        if (!mounted) return;
        if (!identical(auth.activeSession, session)) {
          _showPinError(
            context.tr(
              'تغيّرت جلسة الموظف أثناء الموافقة',
              'Staff session changed during approval',
            ),
          );
          return;
        }
        Navigator.pop(context, approvalId);
        return;
      }
      final manager = await auth.verifyOverridePin(
        merchantId: widget.merchantId,
        pin: _enteredPin,
        minimumRole: widget.requiredRole,
      );
      if (!mounted) return;
      if (!identical(auth.activeSession, session)) {
        _showPinError(
          context.tr(
            'تغيّرت جلسة الموظف أثناء الموافقة',
            'Staff session changed during approval',
          ),
        );
        return;
      }
      if (manager == null) {
        final requiredRoleName = widget.requiredRole.localizedName(isEn);
        _showPinError(
          context.tr(
            'رمز PIN غير صحيح أو ليس لديه رتبة $requiredRoleName',
            'Incorrect PIN or insufficient role ($requiredRoleName required)',
          ),
        );
        return;
      }
      final apprRepo = getIt<ApprovalRepository>();
      final status = widget.isEmergencyCapApplicable
          ? 'emergencyOverride'
          : 'approvedLocally';
      await apprRepo.recordApprovalLog(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        requestedByUserId: widget.requestedByUserId,
        approvedByUserId: manager.id,
        actionType: widget.action.type,
        targetEntityId: widget.action.targetEntityId,
        targetEntityDescription: widget.action.targetEntityDescription,
        requestedValue: widget.action.localizedFormattedValue(isEn),
        policyLimit: widget.policyLimitDescription,
        status: status,
        reason: _reasonController.text.trim().isNotEmpty
            ? _reasonController.text.trim()
            : null,
      );

      if (!mounted) return;
      if (!identical(auth.activeSession, session)) {
        _showPinError(
          context.tr(
            'تغيّرت جلسة الموظف أثناء الموافقة',
            'Staff session changed during approval',
          ),
        );
        return;
      }
      Navigator.pop(context, true);
      final managerRoleName = manager.role.localizedName(isEn);
      showAppSnackBar(
        context,
        context.tr(
          'تم اعتماد العملية بواسطة ${manager.name} ($managerRoleName)',
          'Approved by ${manager.name} ($managerRoleName)',
        ),
        type: AppSnackBarType.success,
      );
    } on PinTemporarilyBlocked catch (error) {
      if (!mounted) return;
      _showPinError(pinCooldownMessage(error.retryAfter, isEnglish: isEn));
    } on StateError catch (error) {
      _showPinError(error.message.toString());
    } catch (_) {
      if (!mounted) return;
      _showPinError(
        context.tr(
          'تعذر إتمام الموافقة، يرجى المحاولة مرة أخرى',
          'Unable to complete approval. Please try again',
        ),
      );
    }
  }

  void _showPinError(String message) {
    if (!mounted) return;
    setState(() {
      _isVerifying = false;
      _enteredPin = '';
      _errorMessage = message;
    });
  }

  @override
  void dispose() {
    _remoteTimer?.cancel();
    _reasonFocusNode.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final (warningAccent, warningContainer) = AppTone.warning.resolveColors(
      context,
    );
    final requiredRoleName = widget.requiredRole.localizedName(
      strings.isEnglish,
    );

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: SingleChildScrollView(
        child: Container(
          width: 400,
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: warningContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(AppIcons.roles, color: warningAccent, size: 24),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.requiredRole == UserRole.owner
                              ? strings.tr('موافقة المالك', 'Owner Approval')
                              : strings.tr(
                                  'موافقة واعتماد المدير',
                                  'Manager Approval',
                                ),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          strings.tr(
                            'تتجاوز العملية حد الصلاحية الحالية',
                            'This action exceeds the current permission limit',
                          ),
                          style: TextStyle(
                            fontSize: 11,
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 16),

              // Details Card
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: semantic.innerTile,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: semantic.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            strings.tr(
                              'العملية: ${widget.action.localizedFormattedValue(strings.isEnglish)}',
                              'Action: ${widget.action.localizedFormattedValue(strings.isEnglish)}',
                            ),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: semantic.danger,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: semantic.infoContainer,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            strings.tr(
                              'مطلوب: $requiredRoleName',
                              'Required: $requiredRoleName',
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: semantic.infoOnContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.action.targetEntityDescription,
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.policyLimitDescription,
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),

              if (widget.isEmergencyCapApplicable) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: semantic.warningContainer,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: semantic.warning.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        AppIcons.info,
                        color: semantic.warningOnContainer,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          strings.tr(
                            'تجاوز طوارئ مصرح للمدير - سيتم توثيق الحالة للتدقيق.',
                            'Authorized manager emergency override - this will be logged for audit.',
                          ),
                          style: TextStyle(
                            fontSize: 11,
                            color: semantic.warningOnContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),
              TextField(
                controller: _reasonController,
                focusNode: _reasonFocusNode,
                enabled: !_isVerifying,
                decoration: InputDecoration(
                  labelText:
                      widget.postingApproval != null &&
                          widget.isEmergencyCapApplicable
                      ? strings.tr(
                          'سبب الموافقة الطارئة (مطلوب)',
                          'Emergency approval reason (required)',
                        )
                      : strings.tr(
                          'ملاحظة الموافقة (اختياري)',
                          'Approval note (optional)',
                        ),
                ),
              ),

              const SizedBox(height: 12),
              if (_remoteWaiting) ...[
                Container(
                  key: const Key('remote-approval-waiting-panel'),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: semantic.infoContainer,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: semantic.info.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        strings.tr(
                          'تم إرسال الطلب لموبايل المالك — بانتظار الموافقة...',
                          'Request sent to owner mobile — waiting for approval...',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: semantic.infoOnContainer,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.tonalIcon(
                            key: const Key('remote-approval-check-now-btn'),
                            onPressed: _pollRemoteDecision,
                            icon: const Icon(AppIcons.refresh, size: 18),
                            label: Text(strings.tr('تحقق الآن', 'Check Now')),
                          ),
                          OutlinedButton(
                            key: const Key('remote-approval-use-local-pin-btn'),
                            onPressed: () => _stopRemoteWaiting(null),
                            child: Text(
                              strings.tr('إدخال PIN محلي', 'Enter Local PIN'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Center(
                  child: Text(
                    strings.tr(
                      'أدخل رمز PIN للمدير / المالك:',
                      'Enter manager / owner PIN:',
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // PIN dots
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(4, (index) {
                    final isFilled = index < _enteredPin.length;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isFilled
                            ? semantic.textPrimary
                            : Colors.transparent,
                        border: Border.all(
                          color: isFilled
                              ? semantic.textPrimary
                              : semantic.textFaint,
                          width: 2,
                        ),
                      ),
                    );
                  }),
                ),

                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: semantic.danger,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],

                const SizedBox(height: 8),
                if (_isVerifying)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(8.0),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else
                  _buildNumericKeypad(semantic),

                if (_remoteAvailable) ...[
                  const Divider(height: 20),
                  FilledButton.tonalIcon(
                    key: const Key('request-remote-owner-approval-btn'),
                    onPressed: _isVerifying || _remoteSending
                        ? null
                        : _sendRemoteApprovalRequest,
                    icon: _remoteSending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(AppIcons.owner, size: 18),
                    label: Text(
                      strings.tr(
                        'إرسال طلب موافقة لموبايل المالك',
                        'Send Approval Request to Owner Mobile',
                      ),
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 4),
              TextButton(
                onPressed: () {
                  _remoteTimer?.cancel();
                  Navigator.pop(
                    context,
                    widget.postingApproval == null ? false : null,
                  );
                },
                style: TextButton.styleFrom(
                  foregroundColor: semantic.textSecondary,
                ),
                child: Text(strings.tr('إلغاء التجاوز', 'Cancel Override')),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildNumericKeypad(AppSemanticColors semantic) {
    final strings = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        const horizontalMargin = 6.0;
        final rawWidth =
            (constraints.maxWidth - (horizontalMargin * 2 * 3)) / 3;
        final buttonWidth = rawWidth.clamp(44.0, 64.0).floorToDouble();
        return Column(
          children: [
            for (var row = 0; row < 3; row++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var col = 1; col <= 3; col++)
                      _buildKeyButton(
                        '${row * 3 + col}',
                        semantic,
                        width: buttonWidth,
                        horizontalMargin: horizontalMargin,
                      ),
                  ],
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: buttonWidth,
                  height: 48,
                  margin: const EdgeInsets.symmetric(
                    horizontal: horizontalMargin,
                  ),
                ),
                _buildKeyButton(
                  '0',
                  semantic,
                  width: buttonWidth,
                  horizontalMargin: horizontalMargin,
                ),
                Container(
                  width: buttonWidth,
                  height: 48,
                  margin: const EdgeInsets.symmetric(
                    horizontal: horizontalMargin,
                  ),
                  child: IconButton(
                    tooltip: strings.tr('مسح رقم', 'Backspace'),
                    icon: const Icon(AppIcons.backspace),
                    onPressed: _isVerifying ? null : _onBackspace,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildKeyButton(
    String label,
    AppSemanticColors semantic, {
    double width = 64,
    double horizontalMargin = 6,
  }) {
    return Container(
      width: width,
      height: 48,
      margin: EdgeInsets.symmetric(horizontal: horizontalMargin),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: _isVerifying ? null : () => _onKeyTap(label),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: semantic.textPrimary,
          ),
        ),
      ),
    );
  }
}
