import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:mini_business_os/app/app_strings.dart';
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
  final _amountFieldKey = GlobalKey();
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
    if (!_formKey.currentState!.validate()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _amountFieldKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 200),
            alignment: 0.4,
          );
        }
      });
      return;
    }
    if (_fromAccount == null || _toAccount == null) {
      showAppSnackBar(
        context,
        context.tr(
          'يرجى اختيار الحساب المحول منه والمحول إليه',
          'Please select both source and destination accounts',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }
    if (_fromAccount!.id == _toAccount!.id) {
      showAppSnackBar(
        context,
        context.tr(
          'لا يمكن التحويل لنفس الحساب',
          'Cannot transfer to the same account',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    final amount = _parseAmount(_amountController.text);
    if (amount == null) return;

    setState(() => _isSaving = true);

    final strings = context.l10n;
    try {
      await widget.partyRepository.transferMoney(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        fromAccountId: _fromAccount!.id,
        toAccountId: _toAccount!.id,
        amount: amount,
        transactionId: _transactionId,
        referenceNumber: _referenceController.text.trim().isEmpty ? null : _referenceController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? strings.tr('تحويل نقدية بين الحسابات', 'Internal cash transfer between accounts')
            : _notesController.text.trim(),
      );

      if (mounted) {
        Navigator.pop(context, true);
        showAppSnackBar(
          context,
          context.tr(
            'تم تحويل النقدية بين الحسابات بنجاح',
            'Funds transferred between accounts successfully',
          ),
          type: AppSnackBarType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        showAppSnackBar(
          context,
          context.tr('فشل التحويل: $e', 'Transfer failed: $e'),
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
    final strings = context.l10n;
    final currencySymbol = (_fromAccount?.currentBalance.currency ?? Money.zero().currency)
        .localizedSymbol(strings.isEnglish);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Row(
        children: [
          Icon(AppIcons.exchange, color: semantic.textPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              strings.tr('تحويل بين الخزائن والحسابات', 'Transfer Between Accounts'),
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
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
                    labelText: strings.tr('من خزينة / حساب *', 'From Account *'),
                    prefixIcon: Icon(AppIcons.moneyOut, color: semantic.danger),
                    errorMaxLines: 3,
                  ),
                  items: widget.moneyAccounts.map((acc) {
                    return DropdownMenuItem(
                      value: acc,
                      child: Text(
                        '${acc.name} (${strings.formatMoney(acc.currentBalance)})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (acc) => setState(() => _fromAccount = acc),
                  validator: (val) => val == null
                      ? strings.tr('يرجى اختيار الحساب المحول منه', 'Please select source account')
                      : null,
                ),
                const SizedBox(height: 12),

                // To Account
                DropdownButtonFormField<MoneyAccount>(
                  initialValue: _toAccount,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: strings.tr('إلى خزينة / حساب *', 'To Account *'),
                    prefixIcon: Icon(AppIcons.moneyIn, color: semantic.success),
                    errorMaxLines: 3,
                  ),
                  items: widget.moneyAccounts.map((acc) {
                    return DropdownMenuItem(
                      value: acc,
                      child: Text(
                        '${acc.name} (${strings.formatMoney(acc.currentBalance)})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (acc) => setState(() => _toAccount = acc),
                  validator: (val) {
                    if (val == null) {
                      return strings.tr('يرجى اختيار الحساب المحول إليه', 'Please select destination account');
                    }
                    if (val.id == _fromAccount?.id) {
                      return strings.tr('يجب اختيار حسابين مختلفين', 'Please select two different accounts');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Amount
                TextFormField(
                  key: _amountFieldKey,
                  controller: _amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.tr(
                      'المبلغ المحول ($currencySymbol) *',
                      'Transfer Amount ($currencySymbol) *',
                    ),
                    prefixIcon: const Icon(AppIcons.credit),
                    errorMaxLines: 3,
                  ),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  validator: (val) => _parseAmount(val ?? '') == null
                      ? strings.tr(
                          'أدخل مبلغًا موجبًا بدقة العملة',
                          'Enter a positive amount matching currency precision',
                        )
                      : null,
                ),
                const SizedBox(height: 12),

                // Reference
                TextFormField(
                  controller: _referenceController,
                  decoration: InputDecoration(
                    labelText: strings.tr(
                      'رقم الإيصال أو المرجع (اختياري)',
                      'Receipt or Reference # (Optional)',
                    ),
                    prefixIcon: const Icon(AppIcons.tag),
                    errorMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 12),

                // Notes
                TextFormField(
                  controller: _notesController,
                  decoration: InputDecoration(
                    labelText: strings.tr('ملاحظات (اختياري)', 'Notes (Optional)'),
                    prefixIcon: const Icon(AppIcons.note),
                    errorMaxLines: 3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submit,
          child: _isSaving
              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: semantic.cardBackground))
              : Text(strings.tr('تأكيد التحويل', 'Confirm Transfer')),
        ),
      ],
    );
  }
}
