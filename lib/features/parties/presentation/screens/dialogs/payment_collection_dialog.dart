import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../../../../../app/app_theme.dart';
import '../../../../../core/money/money.dart';
import '../../../domain/models/customer.dart';
import '../../../domain/models/supplier.dart';
import '../../../domain/models/money_account.dart';
import '../../../domain/models/party_transaction.dart';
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
  }) : assert(customer != null || supplier != null, 'Either customer or supplier must be provided');

  @override
  State<PaymentCollectionDialog> createState() => _PaymentCollectionDialogState();
}

class _PaymentCollectionDialogState extends State<PaymentCollectionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _referenceController = TextEditingController();
  final _notesController = TextEditingController();

  MoneyAccount? _selectedAccount;
  bool _isSaving = false;

  bool get _isCustomer => widget.customer != null;
  String get _partyName => _isCustomer ? widget.customer!.name : widget.supplier!.name;
  Money get _currentBalance => _isCustomer ? widget.customer!.currentBalance : widget.supplier!.currentBalance;

  @override
  void initState() {
    super.initState();
    if (widget.moneyAccounts.isNotEmpty) {
      _selectedAccount = widget.moneyAccounts.firstWhere(
        (a) => a.isDefault,
        orElse: () => widget.moneyAccounts.first,
      );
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
    if (!_formKey.currentState!.validate()) return;
    if (_selectedAccount == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى اختيار الخزينة أو طريقة الدفع')),
      );
      return;
    }

    final val = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (val <= 0) return;

    setState(() => _isSaving = true);

    try {
      final amount = Money.fromMajor(val);
      final txId = const Uuid().v4();

      final tx = PartyTransaction(
        id: txId,
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        partyType: _isCustomer ? PartyType.customer : PartyType.supplier,
        partyId: _isCustomer ? widget.customer!.id : widget.supplier!.id,
        transactionType: _isCustomer ? PartyTransactionType.paymentCollection : PartyTransactionType.paymentSettlement,
        amount: amount,
        direction: _isCustomer ? TransactionDirection.credit : TransactionDirection.debit,
        moneyAccountId: _selectedAccount!.id,
        moneyAccountName: _selectedAccount!.name,
        referenceId: _referenceController.text.trim().isEmpty ? null : _referenceController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? (_isCustomer ? 'سند قبض نقدي' : 'سند دفع وسداد')
            : _notesController.text.trim(),
      );

      await context.read<PartiesCubit>().recordTransaction(
            tx,
            merchantId: widget.merchantId,
            branchId: widget.branchId,
          );

      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_isCustomer ? 'تم تسجيل سند القبض بنجاح' : 'تم تسجيل سند الدفع بنجاح'),
            backgroundColor: AppTheme.emeraldAction,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ: $e'), backgroundColor: AppTheme.roseDanger),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isCustomer ? 'سند قبض / تحصيل من عميل' : 'سند دفع / سداد لمورد';
    final actionColor = _isCustomer ? AppTheme.emeraldAction : AppTheme.amberWarning;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: _isCustomer ? AppTheme.emeraldLight : AppTheme.amberLight,
              child: Icon(
                _isCustomer ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                color: actionColor,
              ),
            ),
            const SizedBox(width: 12),
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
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
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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
                                ? (_isCustomer ? AppTheme.roseDanger : AppTheme.amberWarning)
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
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: _isCustomer ? 'المبلغ المحصل (ج.م) *' : 'المبلغ المدفوع (ج.م) *',
                      hintText: '0.00',
                      prefixIcon: const Icon(Icons.payments_outlined),
                      suffixText: 'ج.م',
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'يرجى إدخال المبلغ';
                      final n = double.tryParse(v.trim());
                      if (n == null || n <= 0) return 'يرجى إدخال مبلغ صحيح أكبر من الصفر';
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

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
                              child: Text(a.name, overflow: TextOverflow.ellipsis),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '(${a.type.arabicName})',
                              style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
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
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton.icon(
            onPressed: _isSaving ? null : _submit,
            icon: _isSaving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.check, size: 18),
            label: Text(_isCustomer ? 'تأكيد القبض' : 'تأكيد السداد'),
            style: ElevatedButton.styleFrom(backgroundColor: actionColor),
          ),
        ],
      ),
    );
  }
}
