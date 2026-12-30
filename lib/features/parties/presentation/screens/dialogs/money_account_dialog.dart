import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../../app/app_strings.dart';
import '../../../../../core/design/app_icons.dart';
import '../../../../../core/design/design_tokens.dart';
import '../../../../../core/money/currency.dart';
import '../../../../../core/money/money.dart';
import '../../../../../core/money/money_input.dart';
import '../../../../../core/ui/app_snack_bar.dart';
import '../../../domain/models/money_account.dart';
import '../../../domain/repositories/party_repository.dart';

class MoneyAccountDialog extends StatefulWidget {
  const MoneyAccountDialog({
    super.key,
    required this.merchantId,
    required this.branchId,
    required this.partyRepository,
    this.initial,
  });

  final String merchantId;
  final String branchId;
  final PartyRepository partyRepository;
  final MoneyAccount? initial;

  @override
  State<MoneyAccountDialog> createState() => _MoneyAccountDialogState();
}

class _MoneyAccountDialogState extends State<MoneyAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.initial?.name ?? '',
  );
  final _openingController = TextEditingController();
  late MoneyAccountType _selectedType =
      widget.initial?.type ?? MoneyAccountType.cash;
  late bool _isDefault = widget.initial?.isDefault ?? false;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _openingController.dispose();
    super.dispose();
  }

  String _formatError(Object error) {
    if (error is StateError) return error.message;
    if (error is ArgumentError) {
      return error.message?.toString() ?? error.toString();
    }
    return error.toString();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      Currency currency;
      try {
        currency = await widget.partyRepository.getPaymentCurrency(
          widget.merchantId,
        );
      } catch (_) {
        currency = Currency.egp;
      }

      final name = _nameController.text.trim();
      final initial = widget.initial;
      final MoneyAccount account;
      if (initial == null) {
        final opening =
            parseOptionalNonNegativeMoney(
              _openingController.text,
              currency: currency,
            ) ??
            Money.zero(currency: currency);
        account = MoneyAccount(
          id: const Uuid().v4(),
          merchantId: widget.merchantId,
          branchId: widget.branchId,
          name: name,
          type: _selectedType,
          openingBalance: opening,
          currentBalance: opening,
          isDefault: _isDefault,
        );
      } else {
        account = initial.copyWith(
          name: name,
          type: _selectedType,
          isDefault: _isDefault,
          updatedAt: DateTime.now(),
        );
      }

      await widget.partyRepository.saveMoneyAccount(account);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initial != null;
    final strings = context.l10n;
    return AlertDialog(
      title: Text(
        isEdit
            ? strings.tr('تعديل الخزينة / الحساب', 'Edit Account')
            : strings.tr('إضافة خزينة / حساب جديد', 'Add New Account'),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('money-account-name-field'),
                controller: _nameController,
                autofocus: true,
                maxLength: 80,
                decoration: InputDecoration(
                  labelText: strings.tr(
                    'اسم الخزينة / الحساب *',
                    'Account Name *',
                  ),
                  hintText: strings.tr(
                    'مثال: الخزينة الفرعية، حساب البنك، محفظة إلكترونية',
                    'e.g., Main Safe, Bank Account, E-Wallet',
                  ),
                  prefixIcon: const Icon(AppIcons.wallet),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return strings.tr(
                      'يرجى إدخال اسم الحساب',
                      'Please enter the account name',
                    );
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<MoneyAccountType>(
                key: const Key('money-account-type-dropdown'),
                initialValue: _selectedType,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: strings.tr('نوع الحساب', 'Account Type'),
                  prefixIcon: const Icon(AppIcons.treasury),
                ),
                items: MoneyAccountType.values
                    .map(
                      (type) => DropdownMenuItem(
                        value: type,
                        child: Text(type.localizedName(strings.isEnglish)),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedType = val);
                },
              ),
              if (!isEdit) ...[
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  key: const Key('money-account-opening-field'),
                  controller: _openingController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: strings.tr(
                      'الرصيد الافتتاحي (اختياري)',
                      'Opening Balance (optional)',
                    ),
                    hintText: '0.00',
                    prefixIcon: const Icon(AppIcons.price),
                  ),
                  validator: (value) => validateOptionalNonNegativeMoney(
                    value,
                    isEnglish: strings.isEnglish,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              SwitchListTile(
                key: const Key('money-account-default-switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  strings.tr('تعيين كحساب افتراضي', 'Set as default account'),
                ),
                value: _isDefault,
                onChanged: (val) => setState(() => _isDefault = val),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(strings.cancel),
        ),
        FilledButton(
          key: const Key('money-account-save-button'),
          onPressed: _saving ? null : _save,
          child: Text(strings.save),
        ),
      ],
    );
  }
}
