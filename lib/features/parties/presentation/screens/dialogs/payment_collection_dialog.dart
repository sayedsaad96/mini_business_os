import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../../app/app_theme.dart';
import '../../../../../core/money/currency.dart';
import '../../../../../core/money/money.dart';
import '../../../../../core/quantity/quantity_input.dart';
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى اختيار الخزينة أو طريقة الدفع')),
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
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('أدخل مبالغ صحيحة لا تتجاوز المستحق لكل فاتورة'),
            ),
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اختر توزيعاً لا يتجاوز مبلغ الدفعة')),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isCustomer
                  ? 'تم تسجيل سند القبض بنجاح'
                  : 'تم تسجيل سند الدفع بنجاح',
            ),
            backgroundColor: AppTheme.emeraldAction,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('حدث خطأ: $e'),
            backgroundColor: AppTheme.roseDanger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isCustomer
        ? 'سند قبض / تحصيل من عميل'
        : 'سند دفع / سداد لمورد';
    final actionColor = _isCustomer
        ? AppTheme.emeraldAction
        : AppTheme.amberWarning;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: _isCustomer
                  ? AppTheme.emeraldLight
                  : AppTheme.amberLight,
              child: Icon(
                _isCustomer
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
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
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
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
                                ? (_isCustomer
                                      ? AppTheme.roseDanger
                                      : AppTheme.amberWarning)
                                : AppTheme.emeraldAction,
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
                      prefixIcon: const Icon(Icons.payments_outlined),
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
                      prefixIcon: Icon(Icons.account_balance_wallet_outlined),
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
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.slateSecondary,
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
                      prefixIcon: Icon(Icons.tag),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Notes (optional)
                  TextFormField(
                    controller: _notesController,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظات وتفاصيل إضافية',
                      hintText: 'مثال: دفعة تحت الحساب',
                      prefixIcon: Icon(Icons.note_alt_outlined),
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
          ElevatedButton.icon(
            onPressed: _isSaving || _currency == null ? null : _submit,
            icon: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check, size: 18),
            label: Text(_isCustomer ? 'تأكيد القبض' : 'تأكيد السداد'),
            style: ElevatedButton.styleFrom(backgroundColor: actionColor),
          ),
        ],
      ),
    );
  }
}
