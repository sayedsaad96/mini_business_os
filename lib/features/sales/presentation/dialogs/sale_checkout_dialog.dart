import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/app_snack_bar.dart';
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
  final TextEditingController _chequeNumberController = TextEditingController();
  final TextEditingController _chequeAmountController = TextEditingController();
  String? _selectedChequeBankId;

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
    _chequeNumberController.dispose();
    _chequeAmountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCubit, PosState>(
      listener: (context, state) {
        if (state.status == PosStatus.checkoutSuccess) {
          Navigator.of(context).pop(true);
        } else if (state.errorMessage != null) {
          showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
        }
      },
      builder: (context, state) {
        final semantic = AppSemanticColors.of(context);
        final total = state.cart.total;

        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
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
                      Row(
                        children: [
                          Icon(AppIcons.pointOfSale, color: semantic.success, size: 28),
                          const SizedBox(width: 8),
                          Text(
                            'إتمام وإنهاء الفاتورة',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: semantic.textPrimary),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(AppIcons.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Big Invoice Total display
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: semantic.successContainer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'المطلوب سداده:',
                          style: TextStyle(color: semantic.successOnContainer.withValues(alpha: 0.75), fontSize: 15),
                        ),
                        Text(
                          total.formatArabic(),
                          style: TextStyle(
                            color: semantic.successOnContainer,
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
                      Expanded(child: Text('المجموع قبل الخصم والضريبة', style: TextStyle(color: semantic.textSecondary))),
                      const SizedBox(width: 8),
                      Text(state.cart.subtotal.formatArabic(), style: TextStyle(color: semantic.textPrimary, fontWeight: FontWeight.w700)),
                    ]),
                    if (state.cart.invoiceDiscount.isPositive)
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Expanded(child: Text('خصم الفاتورة', style: TextStyle(color: semantic.textSecondary))),
                        const SizedBox(width: 8),
                        Text('- ${state.cart.invoiceDiscount.formatArabic()}', style: TextStyle(color: semantic.textPrimary, fontWeight: FontWeight.w700)),
                      ]),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Expanded(child: Text('الضريبة', style: TextStyle(color: semantic.textSecondary))),
                      const SizedBox(width: 8),
                      Text(state.cart.taxAmount.formatArabic(), style: TextStyle(color: semantic.textPrimary, fontWeight: FontWeight.w700)),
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
                    labelColor: semantic.success,
                    unselectedLabelColor: semantic.textSecondary,
                    indicatorColor: semantic.success,
                    indicatorWeight: 3,
                    tabs: const [
                      Tab(icon: Icon(AppIcons.credit), text: 'كاش (نقداً)'),
                      Tab(icon: Icon(AppIcons.wallet), text: 'آجل (شكك)'),
                      Tab(icon: Icon(AppIcons.exchange), text: 'دفع متعدد'),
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
    final semantic = AppSemanticColors.of(context);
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
              prefixIcon: Icon(AppIcons.credit),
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
                backgroundColor: semantic.successContainer,
                labelStyle: TextStyle(color: semantic.success, fontWeight: FontWeight.bold),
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
              color: isSufficient ? semantic.successContainer : semantic.dangerContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isSufficient ? semantic.success : semantic.danger),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      isSufficient ? AppIcons.success : AppIcons.error,
                      color: isSufficient ? semantic.success : semantic.danger,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isSufficient ? 'الباقي للعميل:' : 'المبلغ المدفوع غير كافٍ:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isSufficient ? semantic.success : semantic.danger,
                      ),
                    ),
                  ],
                ),
                Text(
                  change.abs().formatArabic(),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isSufficient ? semantic.success : semantic.danger,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Confirm Button
          FilledButton.icon(
            icon: state.status == PosStatus.checkingOut
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: semantic.cardBackground, strokeWidth: 2))
                : const Icon(AppIcons.success),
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
    final semantic = AppSemanticColors.of(context);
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
                color: semantic.warningContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: semantic.warning),
              ),
              child: Row(
                children: [
                  Icon(AppIcons.warning, color: semantic.warning),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'البيع بالآجل يتطلب اختيار عميل مسجل لإضافة الدين إلى حسابه.',
                      style: TextStyle(fontSize: 13, color: semantic.warningOnContainer),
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
                color: semantic.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: semantic.cardBorder),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('اسم العميل:', style: TextStyle(color: semantic.textSecondary)),
                      Text(
                        state.cart.customerName,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: semantic.textPrimary),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('الرصيد الحالي:', style: TextStyle(color: semantic.textSecondary)),
                      Text(
                        state.selectedCustomer?.currentBalance.formatArabic() ?? '0.00 ج.م',
                        style: TextStyle(fontWeight: FontWeight.bold, color: semantic.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('حد الائتمان:', style: TextStyle(color: semantic.textSecondary)),
                      Text(
                        state.selectedCustomer?.creditLimit != null
                            ? state.selectedCustomer!.creditLimit!.formatArabic()
                            : 'غير محدد',
                        style: TextStyle(color: semantic.textSecondary),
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
                        style: TextStyle(color: semantic.danger, fontWeight: FontWeight.bold, fontSize: 16),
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
              prefixIcon: Icon(AppIcons.edit),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: semantic.warning,
              foregroundColor: semantic.warningContainer,
            ),
            icon: state.status == PosStatus.checkingOut
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: semantic.warningContainer, strokeWidth: 2))
                : const Icon(AppIcons.sales),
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
    final semantic = AppSemanticColors.of(context);
    final total = state.cart.total;

    Money totalAllocated = Money.zero();
    for (final entry in _splitControllers.entries) {
      final amountNum = double.tryParse(entry.value.text.trim()) ?? 0;
      totalAllocated += Money.fromMajor(amountNum);
    }
    final bankAccounts = state.moneyAccounts
        .where((a) => a.type == MoneyAccountType.bank)
        .toList();
    final chequeAmount = Money.fromMajor(
      double.tryParse(_chequeAmountController.text.trim()) ?? 0,
    );
    final selectedCustomer = state.selectedCustomer;
    final canAddCheque =
        bankAccounts.isNotEmpty &&
        selectedCustomer != null &&
        !selectedCustomer.isWalkIn;
    final effectiveChequeAmount = canAddCheque && chequeAmount.isPositive
        ? chequeAmount
        : Money.zero();
    if (canAddCheque &&
        (_selectedChequeBankId == null ||
            !bankAccounts.any((b) => b.id == _selectedChequeBankId))) {
      _selectedChequeBankId = bankAccounts.first.id;
    }

    final totalCovered = totalAllocated + effectiveChequeAmount;
    final remaining = total - totalCovered;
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
                ? AppIcons.credit
                : (account.type == MoneyAccountType.bank ? AppIcons.treasury : AppIcons.smartphone);

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(icon, color: semantic.textSecondary, size: 22),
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

          if (canAddCheque) ...[
            const Divider(height: 20),
            Text(
              'إضافة شيك معلق (غير محصل بعد — يبقى على حساب العميل حتى صرفه):',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: semantic.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const Key('split-cheque-bank-dropdown'),
              initialValue: _selectedChequeBankId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'الحساب البنكي للشيك',
                isDense: true,
              ),
              items: bankAccounts
                  .map(
                    (b) => DropdownMenuItem(value: b.id, child: Text(b.name)),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _selectedChequeBankId = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('split-cheque-number-field'),
                    controller: _chequeNumberController,
                    decoration: const InputDecoration(
                      labelText: 'رقم الشيك',
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('split-cheque-amount-field'),
                    controller: _chequeAmountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'قيمة الشيك المعلق',
                      suffixText: 'ج.م',
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isExact ? semantic.successContainer : semantic.warningContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isExact ? semantic.success : semantic.warning),
            ),
            child: Column(
              children: [
                if (effectiveChequeAmount.isPositive)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'شيك معلق (يُضاف للآجل حتى تحصيله):',
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        ),
                        Text(
                          effectiveChequeAmount.formatArabic(),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: semantic.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isExact ? 'تم توزيع المبلغ بالكامل' : 'المتبقي للتوزيع أو كدين آجل:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isExact ? semantic.success : semantic.warning,
                      ),
                    ),
                    Text(
                      remaining.abs().formatArabic(),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: isExact ? semantic.success : semantic.warning,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          FilledButton.icon(
            icon: state.status == PosStatus.checkingOut
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: semantic.cardBackground, strokeWidth: 2))
                : const Icon(AppIcons.success),
            label: const Text('تأكيد الدفع المتعدد'),
            onPressed: (totalCovered <= total &&
                    (!effectiveChequeAmount.isPositive ||
                        (_chequeNumberController.text.trim().isNotEmpty &&
                            _selectedChequeBankId != null)) &&
                    _discountError == null &&
                    state.status != PosStatus.checkingOut)
                ? () {
                    final payments = <SalePayment>[];
                    for (final entry in _splitControllers.entries) {
                      final val = double.tryParse(entry.value.text.trim()) ?? 0;
                      if (val > 0) {
                        final acc = state.moneyAccounts.firstWhere((a) => a.id == entry.key);
                        final method = acc.type == MoneyAccountType.cash
                            ? PaymentMethod.cash
                            : (acc.type == MoneyAccountType.bank
                                  ? PaymentMethod.bankTransfer
                                  : (acc.name.contains('إنستاباي')
                                        ? PaymentMethod.instapay
                                        : PaymentMethod.wallet));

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
                    final pendingCheque =
                        effectiveChequeAmount.isPositive &&
                                _selectedChequeBankId != null
                            ? PendingChequePayment(
                                bankAccountId: _selectedChequeBankId!,
                                chequeNumber:
                                    _chequeNumberController.text.trim(),
                                amount: effectiveChequeAmount,
                              )
                            : null;
                    context.read<PosCubit>().checkoutSplit(
                      payments: payments,
                      pendingCheque: pendingCheque,
                      requestApproval: widget.requestApproval,
                    );
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
