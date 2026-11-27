import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم اعتماد العملية بواسطة ${manager.name} (${manager.role.arabicName})'),
          backgroundColor: AppTheme.emeraldAction,
        ),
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.verified_user_outlined, color: Color(0xFFD97706), size: 24),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.requiredRole == UserRole.owner ? 'موافقة المالك' : 'موافقة واعتماد المدير',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const Text('تتجاوز العملية حد الصلاحية الحالية', style: TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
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
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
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
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.roseDanger),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'مطلوب: ${widget.requiredRole.arabicName}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(widget.action.targetEntityDescription, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                      const SizedBox(height: 4),
                      Text(widget.policyLimitDescription, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),

                if (widget.isEmergencyCapApplicable) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline, color: Color(0xFFB45309), size: 16),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'تجاوز طوارئ مصرح للمدير (Emergency Cap) - سيتم توثيق الحالة للتدقيق.',
                            style: TextStyle(fontSize: 11, color: Color(0xFFB45309), fontWeight: FontWeight.bold),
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
                    labelStyle: const TextStyle(fontSize: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                        color: isFilled ? AppTheme.slatePrimary : Colors.transparent,
                        border: Border.all(
                          color: isFilled ? AppTheme.slatePrimary : const Color(0xFF94A3B8),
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
                    style: const TextStyle(color: AppTheme.roseDanger, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ],

                const SizedBox(height: 12),
                if (_isVerifying)
                  const Center(child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator()))
                else
                  _buildNumericKeypad(),

                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.pop(context, widget.postingApproval == null ? false : null),
                  child: const Text('إلغاء التجاوز', style: TextStyle(color: AppTheme.slateSecondary)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNumericKeypad() {
    return Column(
      children: [
        for (var row = 0; row < 3; row++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var col = 1; col <= 3; col++)
                  _buildKeyButton('${row * 3 + col}'),
              ],
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 58, height: 42),
            _buildKeyButton('0'),
            Container(
              width: 58,
              height: 42,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              child: IconButton(
                icon: const Icon(Icons.backspace_outlined, size: 20),
                onPressed: _onBackspace,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKeyButton(String label) {
    return Container(
      width: 58,
      height: 42,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          padding: EdgeInsets.zero,
        ),
        onPressed: () => _onKeyTap(label),
        child: Text(
          label,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
        ),
      ),
    );
  }
}
