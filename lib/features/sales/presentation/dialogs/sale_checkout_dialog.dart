import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/money/money.dart';
import '../../../parties/domain/models/customer.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../domain/models/sale_payment.dart';
import '../cubit/pos_cubit.dart';
import '../cubit/pos_state.dart';

class SaleCheckoutDialog extends StatefulWidget {
  const SaleCheckoutDialog({super.key, this.requestApproval});

  final CheckoutApprovalPrompt? requestApproval;

  @override
  State<SaleCheckoutDialog> createState() => _SaleCheckoutDialogState();
}

class _SaleCheckoutDialogState extends State<SaleCheckoutDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late TextEditingController _cashTenderedController;
  late TextEditingController _discountController;
  final TextEditingController _notesController = TextEditingController();

  // Multi-payment method controllers
  final Map<String, TextEditingController> _splitControllers = {};

  Money _tenderedCash = Money.zero();
  Customer? _selectedCreditCustomer;
  String? _discountError;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);

    final posCubit = context.read<PosCubit>();
    final total = posCubit.state.cart.total;
    _tenderedCash = total;
    _cashTenderedController = TextEditingController(text: total.majorUnits.toStringAsFixed(2));
    final discount = posCubit.state.cart.invoiceDiscount;
    _discountController = TextEditingController(text: discount.isZero ? '' : discount.majorUnits.toStringAsFixed(2));

    _selectedCreditCustomer = posCubit.state.selectedCustomer;

    // Initialize split controllers for available accounts
    for (final acc in posCubit.state.moneyAccounts) {
      _splitControllers[acc.id] = TextEditingController(text: '0');
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _cashTenderedController.dispose();
    _discountController.dispose();
    _notesController.dispose();
    for (final c in _splitControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCubit, PosState>(
      listener: (context, state) {
        if (state.status == PosStatus.checkoutSuccess) {
          Navigator.of(context).pop(true);
        } else if (state.errorMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.errorMessage!), backgroundColor: AppTheme.roseDanger),
          );
        }
      },
      builder: (context, state) {
        final total = state.cart.total;

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580, maxHeight: 720),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header with Total Banner
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.point_of_sale_rounded, color: AppTheme.emeraldAction, size: 28),
                            SizedBox(width: 8),
                            Text(
                              'إتمام وإنهاء الفاتورة',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Big Invoice Total display
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.slatePrimary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'المطلوب سداده:',
                            style: TextStyle(color: Colors.white70, fontSize: 15),
                          ),
                          Text(
                            total.formatArabic(),
                            style: const TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (state.cart.taxAmount.isPositive) ...[
                      const SizedBox(height: 8),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        const Expanded(child: Text('المجموع قبل الخصم والضريبة')),
                        const SizedBox(width: 8),
                        Text(state.cart.subtotal.formatArabic()),
                      ]),
                      if (state.cart.invoiceDiscount.isPositive)
                        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          const Expanded(child: Text('خصم الفاتورة')),
                          const SizedBox(width: 8),
                          Text('- ${state.cart.invoiceDiscount.formatArabic()}'),
                        ]),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        const Expanded(child: Text('الضريبة')),
                        const SizedBox(width: 8),
                        Text(state.cart.taxAmount.formatArabic()),
                      ]),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: _discountController,
                      enabled: state.status != PosStatus.checkingOut,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'خصم الفاتورة', suffixText: total.currency.symbolArabic,
                        errorText: _discountError, isDense: true,
                      ),
                      onChanged: _changeInvoiceDiscount,
                    ),
                    const SizedBox(height: 12),

                    // Payment Method Tabs
                    TabBar(
                      controller: _tabController,
                      labelColor: AppTheme.emeraldAction,
                      unselectedLabelColor: AppTheme.slateSecondary,
                      indicatorColor: AppTheme.emeraldAction,
                      indicatorWeight: 3,
                      tabs: const [
                        Tab(icon: Icon(Icons.payments_outlined), text: 'كاش (نقداً)'),
                        Tab(icon: Icon(Icons.account_balance_wallet_outlined), text: 'آجل (شكك)'),
                        Tab(icon: Icon(Icons.call_split_rounded), text: 'دفع متعدد'),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Tab Views
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildCashTab(context, state),
                          _buildCreditTab(context, state),
                          _buildSplitTab(context, state),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _changeInvoiceDiscount(String input) {
    const digits = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
    final text = input.trim().replaceAll('٫', '.').replaceAllMapped(
      RegExp('[٠-٩۰-۹]'), (match) => (digits.indexOf(match[0]!) % 10).toString(),
    );
    final cubit = context.read<PosCubit>();
    final cart = cubit.state.cart;
    final precision = cart.subtotal.currency.decimalDigits;
    if (!RegExp('^\\d{0,12}(?:[.]\\d{0,$precision})?\$').hasMatch(text)) {
      setState(() => _discountError = 'أدخل قيمة خصم صحيحة');
      return;
    }
    final parts = text.split('.');
    final whole = int.tryParse(parts.first) ?? 0;
    final fraction = parts.length == 1 ? 0 : int.tryParse(parts.last.padRight(precision, '0')) ?? 0;
    final discount = Money(whole * cart.subtotal.currency.scaleFactor + fraction, currency: cart.subtotal.currency);
    if (discount > cart.quotedSubtotal) {
      setState(() => _discountError = 'الخصم أكبر من إجمالي الأصناف');
      return;
    }
    final useExactTender = _tenderedCash == cart.total;
    cubit.applyInvoiceDiscount(discount);
    setState(() {
      _discountError = null;
      if (useExactTender) {
        _tenderedCash = cubit.state.cart.total;
        _cashTenderedController.text = _tenderedCash.majorUnits.toStringAsFixed(precision);
      }
    });
  }

  // ==========================================
  // 1. CASH PAYMENT TAB
  // ==========================================
  Widget _buildCashTab(BuildContext context, PosState state) {
    final total = state.cart.total;
    final change = _tenderedCash - total;
    final isSufficient = change >= Money.zero();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('المبلغ المستلم من العميل:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 8),
          TextField(
            controller: _cashTenderedController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            decoration: const InputDecoration(
              suffixText: 'ج.م',
              prefixIcon: Icon(Icons.attach_money),
            ),
            onChanged: (val) {
              final parsed = double.tryParse(val.trim());
              setState(() {
                _tenderedCash = parsed != null ? Money.fromMajor(parsed) : Money.zero();
              });
            },
          ),
          const SizedBox(height: 12),

          // Quick Denomination Chips
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ActionChip(
                label: const Text('المبلغ بالضبط'),
                backgroundColor: AppTheme.emeraldLight,
                labelStyle: const TextStyle(color: AppTheme.emeraldAction, fontWeight: FontWeight.bold),
                onPressed: () {
                  setState(() {
                    _tenderedCash = total;
                    _cashTenderedController.text = total.majorUnits.toStringAsFixed(2);
                  });
                },
              ),
              ...[50, 100, 200, 500].where((d) => d >= total.majorUnits).map((denomination) {
                return ActionChip(
                  label: Text('$denomination ج.م'),
                  onPressed: () {
                    setState(() {
                      _tenderedCash = Money.fromMajor(denomination);
                      _cashTenderedController.text = denomination.toString();
                    });
                  },
                );
              }),
            ],
          ),
          const SizedBox(height: 16),

          // Change Indicator Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isSufficient ? AppTheme.emeraldLight : AppTheme.roseLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isSufficient ? AppTheme.emeraldAction : AppTheme.roseDanger),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      isSufficient ? Icons.check_circle : Icons.error_outline,
                      color: isSufficient ? AppTheme.emeraldAction : AppTheme.roseDanger,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isSufficient ? 'الباقي للعميل:' : 'المبلغ المدفوع غير كافٍ:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isSufficient ? AppTheme.emeraldAction : AppTheme.roseDanger,
                      ),
                    ),
                  ],
                ),
                Text(
                  change.abs().formatArabic(),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isSufficient ? AppTheme.emeraldAction : AppTheme.roseDanger,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Confirm Button
          ElevatedButton.icon(
            icon: state.status == PosStatus.checkingOut
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Icon(Icons.check_circle_outline),
            label: const Text('إتمام الدفع وتسجيل الفاتورة'),
            onPressed: (isSufficient && _discountError == null && state.status != PosStatus.checkingOut)
                ? () {
                    context.read<PosCubit>().checkoutCash(tenderedAmount: _tenderedCash, requestApproval: widget.requestApproval);
                  }
                : null,
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 2. CREDIT PAYMENT TAB (آجل / شكك)
  // ==========================================
  Widget _buildCreditTab(BuildContext context, PosState state) {
    final isGeneralCash =
        state.customers.any(
          (c) => c.id == state.cart.customerId && c.isWalkIn,
        ) &&
        _selectedCreditCustomer == null;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isGeneralCash) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.amberLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.amberWarning),
              ),
              child: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: AppTheme.amberWarning),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'البيع بالآجل يتطلب اختيار عميل مسجل لإضافة الدين إلى حسابه.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF92400E)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text('اختر العميل:', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            DropdownButtonFormField<Customer>(
              initialValue: _selectedCreditCustomer,
              hint: const Text('اختر من قائمة العملاء'),
              items: state.customers.where((c) => !c.isWalkIn).map((c) {
                return DropdownMenuItem(
                  value: c,
                  child: Text('${c.name} (${c.currentBalance.formatArabic()})'),
                );
              }).toList(),
              onChanged: (c) {
                setState(() {
                  _selectedCreditCustomer = c;
                });
                context.read<PosCubit>().selectCustomer(c);
              },
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('اسم العميل:', style: TextStyle(color: AppTheme.slateSecondary)),
                      Text(
                        state.cart.customerName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('الرصيد الحالي:', style: TextStyle(color: AppTheme.slateSecondary)),
                      Text(
                        state.selectedCustomer?.currentBalance.formatArabic() ?? '0.00 ج.م',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('حد الائتمان:', style: TextStyle(color: AppTheme.slateSecondary)),
                      Text(
                        state.selectedCustomer?.creditLimit != null
                            ? state.selectedCustomer!.creditLimit!.formatArabic()
                            : 'غير محدد',
                        style: const TextStyle(color: AppTheme.slateSecondary),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('الرصيد المتوقع بعد الفاتورة:', style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        ((state.selectedCustomer?.currentBalance ?? Money.zero()) + state.cart.total).formatArabic(),
                        style: const TextStyle(color: AppTheme.roseDanger, fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _notesController,
            decoration: const InputDecoration(
              labelText: 'ملاحظات الفاتورة / استحقاق الدين (اختياري)',
              prefixIcon: Icon(Icons.edit_note),
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.amberWarning),
            icon: state.status == PosStatus.checkingOut
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Icon(Icons.receipt_long),
            label: const Text('تسجيل الفاتورة على حساب العميل (آجل)'),
            onPressed: (!isGeneralCash && _discountError == null && state.status != PosStatus.checkingOut)
                ? () {
                    context.read<PosCubit>().checkoutCredit(notes: _notesController.text.trim(), requestApproval: widget.requestApproval);
                  }
                : null,
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 3. SPLIT MULTI-PAYMENT TAB
  // ==========================================
  Widget _buildSplitTab(BuildContext context, PosState state) {
    final total = state.cart.total;

    Money totalAllocated = Money.zero();
    for (final entry in _splitControllers.entries) {
      final amountNum = double.tryParse(entry.value.text.trim()) ?? 0;
      totalAllocated += Money.fromMajor(amountNum);
    }

    final remaining = total - totalAllocated;
    final isExact = remaining.isZero;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('توزيع المبلغ على طرق الدفع:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 10),

          ...state.moneyAccounts.map((account) {
            final controller = _splitControllers.putIfAbsent(account.id, () => TextEditingController(text: '0'));
            final icon = account.type == MoneyAccountType.cash
                ? Icons.payments_outlined
                : (account.type == MoneyAccountType.bank ? Icons.account_balance : Icons.phone_android);

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(icon, color: AppTheme.slateSecondary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: Text(account.name, style: const TextStyle(fontSize: 14)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: controller,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        suffixText: 'ج.م',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isExact ? AppTheme.emeraldLight : AppTheme.amberLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isExact ? AppTheme.emeraldAction : AppTheme.amberWarning),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isExact ? 'تم توزيع المبلغ بالكامل' : 'المتبقي للتوزيع أو كدين آجل:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isExact ? AppTheme.emeraldAction : AppTheme.amberWarning,
                  ),
                ),
                Text(
                  remaining.abs().formatArabic(),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: isExact ? AppTheme.emeraldAction : AppTheme.amberWarning,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          ElevatedButton.icon(
            icon: state.status == PosStatus.checkingOut
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Icon(Icons.check_circle_outline),
            label: const Text('تأكيد الدفع المتعدد'),
            onPressed: (totalAllocated <= total && _discountError == null && state.status != PosStatus.checkingOut)
                ? () {
                    final payments = <SalePayment>[];
                    for (final entry in _splitControllers.entries) {
                      final val = double.tryParse(entry.value.text.trim()) ?? 0;
                      if (val > 0) {
                        final acc = state.moneyAccounts.firstWhere((a) => a.id == entry.key);
                        final method = acc.type == MoneyAccountType.cash
                            ? PaymentMethod.cash
                            : (acc.name.contains('إنستاباي') ? PaymentMethod.instapay : PaymentMethod.wallet);

                        payments.add(SalePayment(
                          id: '',
                          merchantId: '',
                          branchId: '',
                          saleId: '',
                          moneyAccountId: acc.id,
                          amount: Money.fromMajor(val),
                          paymentMethod: method,
                          createdAt: DateTime.now(),
                        ));
                      }
                    }
                    context.read<PosCubit>().checkoutSplit(payments: payments, requestApproval: widget.requestApproval);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
