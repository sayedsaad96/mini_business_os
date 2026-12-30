import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../../app/app_strings.dart';
import '../../../../../core/design/app_colors.dart';
import '../../../../../core/design/app_icons.dart';
import '../../../../../core/design/app_tone.dart';
import '../../../../../core/money/currency.dart';
import '../../../../../core/money/money.dart';
import '../../../../../core/quantity/quantity_input.dart';
import '../../../../../core/ui/app_snack_bar.dart';
import '../../../domain/models/customer.dart';
import '../../../domain/models/supplier.dart';
import '../../../domain/models/money_account.dart';
import '../../../domain/models/party_transaction.dart';
import '../../../domain/models/payment_allocation.dart';
import '../../cubit/parties_cubit.dart';

/// Modal dialog for recording customer collection ("سند قبض") or supplier payment ("سند دفع").
class PaymentCollectionDialog extends StatefulWidget {
  final Customer? customer;
  final Supplier? supplier;
  final List<MoneyAccount> moneyAccounts;
  final String merchantId;
  final String branchId;

  const PaymentCollectionDialog({
    super.key,
    this.customer,
    this.supplier,
    required this.moneyAccounts,
    required this.merchantId,
    required this.branchId,
  }) : assert(
         customer != null || supplier != null,
         'Either customer or supplier must be provided',
       );

  @override
  State<PaymentCollectionDialog> createState() =>
      _PaymentCollectionDialogState();
}

class _PaymentCollectionDialogState extends State<PaymentCollectionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _referenceController = TextEditingController();
  final _notesController = TextEditingController();

  MoneyAccount? _selectedAccount;
  bool _isSaving = false;
  bool _manual = false;
  bool _loadingTargets = false;
  Currency? _currency;
  String? _currencyError;
  String? _targetError;
  List<PaymentTarget> _targets = [];
  final Map<PaymentTarget, TextEditingController> _allocationControllers = {};

  bool get _isCustomer => widget.customer != null;
  String get _partyName =>
      _isCustomer ? widget.customer!.name : widget.supplier!.name;
  Money get _currentBalance {
    final balance = _isCustomer
        ? widget.customer!.currentBalance
        : widget.supplier!.currentBalance;
    return Money(balance.minorUnits, currency: _currency ?? balance.currency);
  }

  @override
  void initState() {
    super.initState();
    _loadCurrency();
    if (widget.moneyAccounts.isNotEmpty) {
      _selectedAccount = widget.moneyAccounts.firstWhere(
        (a) => a.isDefault,
        orElse: () => widget.moneyAccounts.first,
      );
    }
  }

  Future<void> _loadCurrency() async {
    try {
      final currency = await context.read<PartiesCubit>().getPaymentCurrency(
        widget.merchantId,
      );
      if (mounted) setState(() => _currency = currency);
    } catch (_) {
      if (mounted) {
        setState(
          () => _currencyError = context.tr(
            'تعذر تحميل عملة النشاط',
            'Failed to load business currency',
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    _notesController.dispose();
    for (final controller in _allocationControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadTargets() async {
    setState(() {
      _loadingTargets = true;
      _targetError = null;
    });
    try {
      final targets = await context.read<PartiesCubit>().getPaymentTargets(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        partyType: _isCustomer ? PartyType.customer : PartyType.supplier,
        partyId: _isCustomer ? widget.customer!.id : widget.supplier!.id,
      );
      if (!mounted) return;
      setState(() {
        _targets = targets;
        for (final target in targets) {
          _allocationControllers.putIfAbsent(target, TextEditingController.new);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _targetError = context.tr(
            'تعذر تحميل الفواتير: $e',
            'Failed to load invoices: $e',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingTargets = false);
    }
  }

  Money? _parseAmount(String value) {
    final currency = _currency;
    if (currency == null) return null;
    try {
      final amount = parseQuantityInput(value, scale: currency.scaleFactor);
      return Money(amount.rawValue, currency: currency);
    } on ArgumentError {
      return null;
    }
  }

  Future<void> _submit() async {
    if (_isSaving || _currency == null) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedAccount == null) {
      showAppSnackBar(
        context,
        context.tr(
          'يرجى اختيار الخزينة أو طريقة الدفع',
          'Please select a cash account or payment method',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    final amount = _parseAmount(_amountController.text);
    if (amount == null || !amount.isPositive) return;
    List<PaymentAllocationRequest>? allocations;
    if (_manual) {
      if (_loadingTargets || _targetError != null) return;
      allocations = [];
      var total = BigInt.zero;
      for (final target in _targets) {
        if (target.needsReview) continue;
        final text = _allocationControllers[target]!.text.trim();
        if (text.isEmpty) continue;
        final value = _parseAmount(text);
        if (value == null || !value.isPositive || value > target.outstanding) {
          showAppSnackBar(
            context,
            context.tr(
              'أدخل مبالغ صحيحة لا تتجاوز المستحق لكل فاتورة',
              'Enter valid amounts that do not exceed each invoice balance',
            ),
            type: AppSnackBarType.warning,
          );
          return;
        }
        total += BigInt.from(value.minorUnits);
        allocations.add(
          PaymentAllocationRequest(
            invoiceId: target.invoiceId,
            installmentId: target.installmentId,
            amount: value,
          ),
        );
      }
      if (total > BigInt.from(amount.minorUnits)) {
        showAppSnackBar(
          context,
          context.tr(
            'اختر توزيعاً لا يتجاوز مبلغ الدفعة',
            'Choose an allocation that does not exceed the payment amount',
          ),
          type: AppSnackBarType.warning,
        );
        return;
      }
    }

    setState(() => _isSaving = true);

    final strings = context.l10n;
    try {
      final txId = const Uuid().v4();

      final tx = PartyTransaction(
        id: txId,
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        partyType: _isCustomer ? PartyType.customer : PartyType.supplier,
        partyId: _isCustomer ? widget.customer!.id : widget.supplier!.id,
        transactionType: _isCustomer
            ? PartyTransactionType.paymentCollection
            : PartyTransactionType.paymentSettlement,
        amount: amount,
        direction: _isCustomer
            ? TransactionDirection.credit
            : TransactionDirection.debit,
        moneyAccountId: _selectedAccount!.id,
        moneyAccountName: _selectedAccount!.name,
        referenceId: _referenceController.text.trim().isEmpty
            ? null
            : _referenceController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? (_isCustomer
                  ? strings.tr('سند قبض نقدي', 'Cash receipt voucher')
                  : strings.tr('سند دفع وسداد', 'Payment voucher'))
            : _notesController.text.trim(),
      );

      await context.read<PartiesCubit>().recordTransaction(
        tx,
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        allocations: allocations,
      );

      if (mounted) {
        Navigator.of(context).pop(true);
        showAppSnackBar(
          context,
          _isCustomer
              ? context.tr(
                  'تم تسجيل سند القبض بنجاح',
                  'Receipt voucher recorded successfully',
                )
              : context.tr(
                  'تم تسجيل سند الدفع بنجاح',
                  'Payment voucher recorded successfully',
                ),
          type: AppSnackBarType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          context.tr('حدث خطأ: $e', 'An error occurred: $e'),
          type: AppSnackBarType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final currencySymbol = (_currency ?? Money.zero().currency).localizedSymbol(
      strings.isEnglish,
    );
    final tone = _isCustomer ? AppTone.success : AppTone.warning;
    final (actionColor, actionContainer) = tone.resolveColors(context);
    final title = _isCustomer
        ? strings.tr('سند قبض / تحصيل من عميل', 'Customer Receipt Voucher')
        : strings.tr('سند دفع / سداد لمورد', 'Supplier Payment Voucher');

    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          CircleAvatar(
            backgroundColor: actionContainer,
            child: Icon(
              _isCustomer ? AppIcons.moneyIn : AppIcons.moneyOut,
              color: actionColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Party summary banner
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.innerTile,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: semantic.cardBorder),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      _partyName,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      strings.tr(
                        'الرصيد: ${strings.formatMoney(_currentBalance)}',
                        'Balance: ${strings.formatMoney(_currentBalance)}',
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: _currentBalance.isPositive
                            ? (_isCustomer ? semantic.danger : semantic.warning)
                            : semantic.success,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Amount
              TextFormField(
                controller: _amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _isCustomer
                      ? strings.tr(
                          'المبلغ المحصل ($currencySymbol) *',
                          'Collected Amount ($currencySymbol) *',
                        )
                      : strings.tr(
                          'المبلغ المدفوع ($currencySymbol) *',
                          'Paid Amount ($currencySymbol) *',
                        ),
                  hintText: '0.00',
                  prefixIcon: const Icon(AppIcons.credit),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return strings.tr(
                      'يرجى إدخال المبلغ',
                      'Please enter the amount',
                    );
                  }
                  final n = _parseAmount(v);
                  if (n == null || !n.isPositive) {
                    return strings.tr(
                      'يرجى إدخال مبلغ صحيح حتى منزلتين عشريتين',
                      'Enter a valid amount up to 2 decimal places',
                    );
                  }
                  return null;
                },
              ),
              if (_currencyError != null) Text(_currencyError!),
              const SizedBox(height: 14),

              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _manual
                      ? strings.tr('توزيع يدوي', 'Manual Allocation')
                      : strings.tr(
                          'توزيع تلقائي على الأقدم',
                          'Auto-allocate Oldest First',
                        ),
                ),
                value: _manual,
                onChanged: _isSaving
                    ? null
                    : (value) {
                        setState(() => _manual = value);
                        if (value && _targets.isEmpty) _loadTargets();
                      },
              ),
              if (_manual) ...[
                Text(
                  strings.tr(
                    'أي مبلغ غير موزع يبقى رصيداً غير مخصص.',
                    'Any unallocated amount remains as unallocated credit.',
                  ),
                ),
                if (_loadingTargets)
                  const Center(child: CircularProgressIndicator())
                else if (_targetError != null) ...[
                  Text(_targetError!),
                  TextButton(
                    onPressed: _loadTargets,
                    child: Text(strings.retry),
                  ),
                ] else if (_targets.isEmpty)
                  Text(
                    strings.tr(
                      'لا توجد فواتير مستحقة للتوزيع',
                      'No open invoices available for allocation',
                    ),
                  )
                else
                  for (final target in _targets)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextFormField(
                        enabled: !target.needsReview && !_isSaving,
                        controller: _allocationControllers[target],
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: strings.tr(
                            'فاتورة ${target.invoiceNumber}${target.installmentId == null ? '' : ' - قسط ${strings.formatDate(target.dueDate)}'}${target.isReopenedBalance ? ' - رصيد عاد بعد عكس الشيك' : ''}',
                            'Invoice ${target.invoiceNumber}${target.installmentId == null ? '' : ' - Installment ${strings.formatDate(target.dueDate)}'}${target.isReopenedBalance ? ' - Reopened after cheque reversal' : ''}',
                          ),
                          helperText: target.needsReview
                              ? strings.tr(
                                  'تحتاج مراجعة سندات قديمة غير مرتبطة',
                                  'Requires review of unlinked legacy vouchers',
                                )
                              : strings.tr(
                                  'المستحق: ${strings.formatMoney(target.outstanding)}',
                                  'Due: ${strings.formatMoney(target.outstanding)}',
                                ),
                        ),
                      ),
                    ),
                const SizedBox(height: 14),
              ],

              // Money Account Selector
              DropdownButtonFormField<MoneyAccount>(
                initialValue: _selectedAccount,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: strings.tr(
                    'الخزينة / طريقة الدفع *',
                    'Cash Account / Payment Method *',
                  ),
                  prefixIcon: const Icon(AppIcons.wallet),
                ),
                items: widget.moneyAccounts.map((a) {
                  return DropdownMenuItem(
                    value: a,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(a.name, overflow: TextOverflow.ellipsis),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '(${a.type.localizedName(strings.isEnglish)})',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (val) => setState(() => _selectedAccount = val),
              ),
              const SizedBox(height: 14),

              // Reference (optional)
              TextFormField(
                controller: _referenceController,
                decoration: InputDecoration(
                  labelText: strings.tr(
                    'رقم الإيصال / مرجع التحويل (اختياري)',
                    'Receipt / Transfer Reference (Optional)',
                  ),
                  hintText: strings.tr(
                    'مثال: إيصال 102 أو مرجع إنستاباي',
                    'e.g. Receipt 102 or InstaPay ref',
                  ),
                  prefixIcon: const Icon(AppIcons.tag),
                ),
              ),
              const SizedBox(height: 14),

              // Notes (optional)
              TextFormField(
                controller: _notesController,
                decoration: InputDecoration(
                  labelText: strings.tr(
                    'ملاحظات وتفاصيل إضافية',
                    'Notes & Additional Details',
                  ),
                  hintText: strings.tr(
                    'مثال: دفعة تحت الحساب',
                    'e.g. Payment on account',
                  ),
                  prefixIcon: const Icon(AppIcons.note),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: Text(strings.cancel),
        ),
        FilledButton.icon(
          onPressed: _isSaving || _currency == null ? null : _submit,
          icon: _isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: actionContainer,
                  ),
                )
              : const Icon(AppIcons.success, size: 18),
          label: Text(
            _isCustomer
                ? strings.tr('تأكيد القبض', 'Confirm Receipt')
                : strings.tr('تأكيد السداد', 'Confirm Payment'),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: actionColor,
            foregroundColor: actionContainer,
          ),
        ),
      ],
    );
  }
}
