import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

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
      if (mounted) setState(() => _currencyError = 'تعذر تحميل عملة النشاط');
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
      if (mounted) setState(() => _targetError = 'تعذر تحميل الفواتير: $e');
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
        'يرجى اختيار الخزينة أو طريقة الدفع',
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
            'أدخل مبالغ صحيحة لا تتجاوز المستحق لكل فاتورة',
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
          'اختر توزيعاً لا يتجاوز مبلغ الدفعة',
          type: AppSnackBarType.warning,
        );
        return;
      }
    }

    setState(() => _isSaving = true);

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
            ? (_isCustomer ? 'سند قبض نقدي' : 'سند دفع وسداد')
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
              ? 'تم تسجيل سند القبض بنجاح'
              : 'تم تسجيل سند الدفع بنجاح',
          type: AppSnackBarType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          'حدث خطأ: $e',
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
    final tone = _isCustomer ? AppTone.success : AppTone.warning;
    final (actionColor, actionContainer) = tone.resolveColors(context);
    final title = _isCustomer
        ? 'سند قبض / تحصيل من عميل'
        : 'سند دفع / سداد لمورد';

    return AlertDialog(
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
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
                // Party summary banner
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.innerTile,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: semantic.cardBorder),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _partyName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'الرصيد: ${_currentBalance.formatArabic()}',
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
                        ? 'المبلغ المحصل (${_currency?.symbolArabic ?? 'ج.م'}) *'
                        : 'المبلغ المدفوع (${_currency?.symbolArabic ?? 'ج.م'}) *',
                    hintText: '0.00',
                    prefixIcon: const Icon(AppIcons.credit),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'يرجى إدخال المبلغ';
                    }
                    final n = _parseAmount(v);
                    if (n == null || !n.isPositive) {
                      return 'يرجى إدخال مبلغ صحيح حتى منزلتين عشريتين';
                    }
                    return null;
                  },
                ),
                if (_currencyError != null) Text(_currencyError!),
                const SizedBox(height: 14),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _manual ? 'توزيع يدوي' : 'توزيع تلقائي على الأقدم',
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
                  const Text('أي مبلغ غير موزع يبقى رصيداً غير مخصص.'),
                  if (_loadingTargets)
                    const Center(child: CircularProgressIndicator())
                  else if (_targetError != null) ...[
                    Text(_targetError!),
                    TextButton(
                      onPressed: _loadTargets,
                      child: const Text('إعادة المحاولة'),
                    ),
                  ] else if (_targets.isEmpty)
                    const Text('لا توجد فواتير مستحقة للتوزيع')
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
                            labelText:
                                'فاتورة ${target.invoiceNumber}${target.installmentId == null ? '' : ' - قسط ${target.dueDate.year}/${target.dueDate.month}/${target.dueDate.day}'}${target.isReopenedBalance ? ' - رصيد عاد بعد عكس الشيك' : ''}',
                            helperText: target.needsReview
                                ? 'تحتاج مراجعة سندات قديمة غير مرتبطة'
                                : 'المستحق: ${target.outstanding.formatArabic()}',
                          ),
                        ),
                      ),
                  const SizedBox(height: 14),
                ],

                // Money Account Selector
                DropdownButtonFormField<MoneyAccount>(
                  initialValue: _selectedAccount,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'الخزينة / طريقة الدفع *',
                    prefixIcon: Icon(AppIcons.wallet),
                  ),
                  items: widget.moneyAccounts.map((a) {
                    return DropdownMenuItem(
                      value: a,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              a.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '(${a.type.arabicName})',
                            style: TextStyle(
                              fontSize: 11,
                              color: semantic.textSecondary,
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
                  decoration: const InputDecoration(
                    labelText: 'رقم الإيصال / مرجع التحويل (اختياري)',
                    hintText: 'مثال: إيصال 102 أو مرجع إنستاباي',
                    prefixIcon: Icon(AppIcons.tag),
                  ),
                ),
                const SizedBox(height: 14),

                // Notes (optional)
                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات وتفاصيل إضافية',
                    hintText: 'مثال: دفعة تحت الحساب',
                    prefixIcon: Icon(AppIcons.note),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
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
          label: Text(_isCustomer ? 'تأكيد القبض' : 'تأكيد السداد'),
          style: FilledButton.styleFrom(
            backgroundColor: actionColor,
            foregroundColor: actionContainer,
          ),
        ),
      ],
    );
  }
}
