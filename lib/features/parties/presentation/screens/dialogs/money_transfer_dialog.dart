import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:mini_business_os/core/design/app_colors.dart';
import 'package:mini_business_os/core/design/app_icons.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity_input.dart';
import 'package:mini_business_os/core/ui/app_snack_bar.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';

/// Modal dialog for transferring money between internal accounts (e.g. Drawer to Bank deposit).
class MoneyTransferDialog extends StatefulWidget {
  final List<MoneyAccount> moneyAccounts;
  final String merchantId;
  final String branchId;
  final PartyRepository partyRepository;

  const MoneyTransferDialog({
    super.key,
    required this.moneyAccounts,
    required this.merchantId,
    required this.branchId,
    required this.partyRepository,
  });

  @override
  State<MoneyTransferDialog> createState() => _MoneyTransferDialogState();
}

class _MoneyTransferDialogState extends State<MoneyTransferDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _referenceController = TextEditingController();
  final _notesController = TextEditingController();
  final _transactionId = const Uuid().v4();

  MoneyAccount? _fromAccount;
  MoneyAccount? _toAccount;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    if (widget.moneyAccounts.length >= 2) {
      _fromAccount = widget.moneyAccounts.firstWhere((a) => a.type == MoneyAccountType.cash, orElse: () => widget.moneyAccounts[0]);
      _toAccount = widget.moneyAccounts.firstWhere((a) => a.id != _fromAccount!.id, orElse: () => widget.moneyAccounts[1]);
    } else if (widget.moneyAccounts.isNotEmpty) {
      _fromAccount = widget.moneyAccounts.first;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_fromAccount == null || _toAccount == null) {
      showAppSnackBar(
        context,
        'يرجى اختيار الحساب المحول منه والمحول إليه',
        type: AppSnackBarType.warning,
      );
      return;
    }
    if (_fromAccount!.id == _toAccount!.id) {
      showAppSnackBar(
        context,
        'لا يمكن التحويل لنفس الحساب',
        type: AppSnackBarType.warning,
      );
      return;
    }

    final amount = _parseAmount(_amountController.text);
    if (amount == null) return;

    setState(() => _isSaving = true);

    try {
      await widget.partyRepository.transferMoney(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        fromAccountId: _fromAccount!.id,
        toAccountId: _toAccount!.id,
        amount: amount,
        transactionId: _transactionId,
        referenceNumber: _referenceController.text.trim().isEmpty ? null : _referenceController.text.trim(),
        notes: _notesController.text.trim().isEmpty ? 'تحويل نقدية بين الحسابات' : _notesController.text.trim(),
      );

      if (mounted) {
        Navigator.pop(context, true);
        showAppSnackBar(
          context,
          'تم تحويل النقدية بين الحسابات بنجاح',
          type: AppSnackBarType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        showAppSnackBar(
          context,
          'فشل التحويل: $e',
          type: AppSnackBarType.error,
        );
      }
    }
  }

  Money? _parseAmount(String text) {
    final currency = _fromAccount?.currentBalance.currency ?? Money.zero().currency;
    try {
      final quantity = parseQuantityInput(text, scale: currency.scaleFactor);
      return quantity.isPositive ? Money(quantity.rawValue, currency: currency) : null;
    } on ArgumentError {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Icon(AppIcons.exchange, color: semantic.textPrimary),
          const SizedBox(width: 8),
          const Text('تحويل بين الخزائن والحسابات', style: TextStyle(fontSize: 16)),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // From Account
              DropdownButtonFormField<MoneyAccount>(
                initialValue: _fromAccount,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'من خزينة / حساب *',
                  prefixIcon: Icon(AppIcons.moneyOut, color: semantic.danger),
                ),
                items: widget.moneyAccounts.map((acc) {
                  return DropdownMenuItem(
                    value: acc,
                    child: Text('${acc.name} (${acc.currentBalance.formatArabic()})', overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (acc) => setState(() => _fromAccount = acc),
                validator: (val) => val == null ? 'يرجى اختيار الحساب المحول منه' : null,
              ),
              const SizedBox(height: 12),

              // To Account
              DropdownButtonFormField<MoneyAccount>(
                initialValue: _toAccount,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'إلى خزينة / حساب *',
                  prefixIcon: Icon(AppIcons.moneyIn, color: semantic.success),
                ),
                items: widget.moneyAccounts.map((acc) {
                  return DropdownMenuItem(
                    value: acc,
                    child: Text('${acc.name} (${acc.currentBalance.formatArabic()})', overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (acc) => setState(() => _toAccount = acc),
                validator: (val) {
                  if (val == null) return 'يرجى اختيار الحساب المحول إليه';
                  if (val.id == _fromAccount?.id) return 'يجب اختيار حسابين مختلفين';
                  return null;
                },
              ),
              const SizedBox(height: 12),

              // Amount
              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'المبلغ المحول (ج.م) *',
                  prefixIcon: Icon(AppIcons.credit),
                ),
                style: const TextStyle(fontWeight: FontWeight.bold),
                validator: (val) => _parseAmount(val ?? '') == null
                    ? 'أدخل مبلغًا موجبًا بدقة العملة'
                    : null,
              ),
              const SizedBox(height: 12),

              // Reference
              TextFormField(
                controller: _referenceController,
                decoration: const InputDecoration(
                  labelText: 'رقم الإيصال أو المرجع (اختياري)',
                  prefixIcon: Icon(AppIcons.tag),
                ),
              ),
              const SizedBox(height: 12),

              // Notes
              TextFormField(
                controller: _notesController,
                decoration: const InputDecoration(
                  labelText: 'ملاحظات (اختياري)',
                  prefixIcon: Icon(AppIcons.note),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submit,
          child: _isSaving
              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: semantic.cardBackground))
              : const Text('تأكيد التحويل'),
        ),
      ],
    );
  }
}
