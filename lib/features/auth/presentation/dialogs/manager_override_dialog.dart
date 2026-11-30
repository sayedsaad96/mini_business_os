import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/ui/app_snack_bar.dart';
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
    return ManagerOverrideDialog(
      merchantId: review.context.merchantId, branchId: review.context.branchId,
      requestedByUserId: review.context.actorId,
      action: ApprovalAction(
        type: terms.discountMinor > 0 ? ApprovalActionType.discount : ApprovalActionType.priceOverride,
        targetEntityId: review.request.transactionId, targetEntityDescription: 'فاتورة نقطة البيع',
        requestedAmount: Money(terms.discountMinor),
      ),
      policyLimitDescription: 'اعتماد ${review.requiredRole.arabicName}',
      requiredRole: review.requiredRole, isEmergencyCapApplicable: review.emergency,
      postingApproval: review,
    );
  }

  factory ManagerOverrideDialog.forExpense(PostingApprovalRequired review) {
    final terms = review.request.expenseTerms!;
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
      policyLimitDescription: 'اعتماد ${review.requiredRole.arabicName}',
      requiredRole: review.requiredRole,
      postingApproval: review,
    );
  }

  factory ManagerOverrideDialog.forShift(PostingApprovalRequired review) {
    final terms = review.request.shiftCloseTerms!;
    return ManagerOverrideDialog(
      merchantId: review.context.merchantId, branchId: review.context.branchId,
      requestedByUserId: review.context.actorId,
      action: ApprovalAction(type: ApprovalActionType.shiftVariance, targetEntityId: review.request.transactionId,
        targetEntityDescription: 'إقفال الوردية', requestedAmount: Money(terms.amountMinor)),
      policyLimitDescription: 'اعتماد المسؤول', requiredRole: review.requiredRole, postingApproval: review,
    );
  }

  factory ManagerOverrideDialog.forReturn(PostingApprovalRequired review) {
    final terms = review.request.returnTerms!;
    final voiding = review.request.action == saleVoidAction || review.request.action == purchaseVoidAction;
    return ManagerOverrideDialog(
      merchantId: review.context.merchantId, branchId: review.context.branchId,
      requestedByUserId: review.context.actorId,
      action: ApprovalAction(
        type: isInvoicePriceCreditAction(review.request.action)
            ? ApprovalActionType.priceOverride
            : (voiding ? ApprovalActionType.cancellation : ApprovalActionType.refund),
        targetEntityId: review.request.transactionId,
        targetEntityDescription: terms.description,
        requestedAmount: Money(terms.amountMinor),
      ),
      policyLimitDescription: 'اعتماد ${review.requiredRole.arabicName}',
      requiredRole: review.requiredRole, postingApproval: review,
    );
  }

  @override
  State<ManagerOverrideDialog> createState() => _ManagerOverrideDialogState();
}

class _ManagerOverrideDialogState extends State<ManagerOverrideDialog> {
  final _reasonController = TextEditingController();
  String _enteredPin = '';
  String? _errorMessage;
  bool _isVerifying = false;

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
    final auth = getIt<StaffAuthService>();
    final session = auth.activeSession;
    final validOperator = session != null && session.merchantId == widget.merchantId &&
        session.branchId == widget.branchId && session.userId == widget.requestedByUserId;
    if (!validOperator) {
      _showPinError('جلسة الموظف غير متاحة للموافقة');
      return;
    }

    try {
      final review = widget.postingApproval;
      if (review != null) {
        final approvalId = await getIt<LocalPostingApprovals>().approve(
          review, pin: _enteredPin, reason: _reasonController.text,
        );
        if (!mounted) return;
        if (!identical(auth.activeSession, session)) {
          _showPinError('تغيّرت جلسة الموظف أثناء الموافقة');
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
        _showPinError('تغيّرت جلسة الموظف أثناء الموافقة');
        return;
      }
      if (manager == null) {
        _showPinError('رمز PIN غير صحيح أو ليس لديه رتبة ${widget.requiredRole.arabicName}');
        return;
      }
      final apprRepo = getIt<ApprovalRepository>();
      final status = widget.isEmergencyCapApplicable ? 'emergencyOverride' : 'approvedLocally';
      await apprRepo.recordApprovalLog(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        requestedByUserId: widget.requestedByUserId,
        approvedByUserId: manager.id,
        actionType: widget.action.type,
        targetEntityId: widget.action.targetEntityId,
        targetEntityDescription: widget.action.targetEntityDescription,
        requestedValue: widget.action.formattedValue,
        policyLimit: widget.policyLimitDescription,
        status: status,
        reason: _reasonController.text.trim().isNotEmpty ? _reasonController.text.trim() : null,
      );

      if (!mounted) return;
      if (!identical(auth.activeSession, session)) {
        _showPinError('تغيّرت جلسة الموظف أثناء الموافقة');
        return;
      }
      Navigator.pop(context, true);
      showAppSnackBar(
        context,
        'تم اعتماد العملية بواسطة ${manager.name} (${manager.role.arabicName})',
        type: AppSnackBarType.success,
      );
    } on PinTemporarilyBlocked catch (error) {
      _showPinError(pinCooldownMessage(error.retryAfter));
    } on StateError catch (error) {
      _showPinError(error.message.toString());
    } catch (_) {
      _showPinError('تعذر إتمام الموافقة، يرجى المحاولة مرة أخرى');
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
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (warningAccent, warningContainer) = AppTone.warning.resolveColors(context);

    return Dialog(
      child: SingleChildScrollView(
        child: Container(
          width: 400,
          padding: const EdgeInsets.all(20),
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
                        Text(widget.requiredRole == UserRole.owner ? 'موافقة المالك' : 'موافقة واعتماد المدير',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        Text('تتجاوز العملية حد الصلاحية الحالية', style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),

              // Details Card
              Container(
                padding: const EdgeInsets.all(12),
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
                            'العملية: ${widget.action.formattedValue}',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.danger),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: semantic.infoContainer,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'مطلوب: ${widget.requiredRole.arabicName}',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: semantic.infoOnContainer),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(widget.action.targetEntityDescription, style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                    const SizedBox(height: 4),
                    Text(widget.policyLimitDescription, style: TextStyle(fontSize: 12, color: semantic.textSecondary, fontWeight: FontWeight.w500)),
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
                    border: Border.all(color: semantic.warning.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(AppIcons.info, color: semantic.warningOnContainer, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'تجاوز طوارئ مصرح للمدير (Emergency Cap) - سيتم توثيق الحالة للتدقيق.',
                          style: TextStyle(fontSize: 11, color: semantic.warningOnContainer, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),
              TextField(
                controller: _reasonController,
                enabled: !_isVerifying,
                decoration: InputDecoration(
                  labelText: widget.postingApproval != null && widget.isEmergencyCapApplicable
                      ? 'سبب الموافقة الطارئة (مطلوب)' : 'ملاحظة الموافقة (اختياري)',
                ),
              ),

              const SizedBox(height: 16),
              const Center(
                child: Text('أدخل رمز PIN للمدير / المالك:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
              const SizedBox(height: 10),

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
                      color: isFilled ? semantic.textPrimary : Colors.transparent,
                      border: Border.all(
                        color: isFilled ? semantic.textPrimary : semantic.textFaint,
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
                  style: TextStyle(color: semantic.danger, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ],

              const SizedBox(height: 12),
              if (_isVerifying)
                const Center(child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator()))
              else
                _buildNumericKeypad(semantic),

              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(context, widget.postingApproval == null ? false : null),
                style: TextButton.styleFrom(
                  foregroundColor: semantic.textSecondary,
                ),
                child: const Text('إلغاء التجاوز'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNumericKeypad(AppSemanticColors semantic) {
    return Column(
      children: [
        for (var row = 0; row < 3; row++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var col = 1; col <= 3; col++)
                  _buildKeyButton('${row * 3 + col}', semantic),
              ],
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 58, height: 42),
            _buildKeyButton('0', semantic),
            Container(
              width: 58,
              height: 42,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              child: IconButton(
                icon: const Icon(AppIcons.backspace, size: 20),
                onPressed: _onBackspace,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKeyButton(String label, AppSemanticColors semantic) {
    return Container(
      width: 58,
      height: 42,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
        ),
        onPressed: () => _onKeyTap(label),
        child: Text(
          label,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: semantic.textPrimary),
        ),
      ),
    );
  }
}
