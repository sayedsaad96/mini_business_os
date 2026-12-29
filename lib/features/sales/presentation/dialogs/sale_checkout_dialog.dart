import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/money/money_input.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../commercial/presentation/feature_gate.dart';
import '../../../parties/domain/models/customer.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../domain/models/sale_payment.dart';
import '../cubit/pos_cubit.dart';
import '../cubit/pos_state.dart';
import '../widgets/replacement_alert.dart';

enum _CheckoutPaymentMode { cash, credit, split }

class _SplitComputation {
  final Map<String, Money> accountAmounts;
  final Money totalAllocated;
  final List<MoneyAccount> bankAccounts;
  final bool canAddCheque;
  final Money effectiveChequeAmount;
  final Money totalCovered;
  final Money remaining;
  final bool hasInvalidInput;

  const _SplitComputation({
    required this.accountAmounts,
    required this.totalAllocated,
    required this.bankAccounts,
    required this.canAddCheque,
    required this.effectiveChequeAmount,
    required this.totalCovered,
    required this.remaining,
    required this.hasInvalidInput,
  });

  bool get isExact => !hasInvalidInput && remaining.isZero;
  bool get isOverAllocated => !hasInvalidInput && remaining.isNegative;
}

class SaleCheckoutDialog extends StatefulWidget {
  const SaleCheckoutDialog({super.key, this.requestApproval});

  final CheckoutApprovalPrompt? requestApproval;

  @override
  State<SaleCheckoutDialog> createState() => _SaleCheckoutDialogState();
}

class _SaleCheckoutDialogState extends State<SaleCheckoutDialog> {
  _CheckoutPaymentMode _paymentMode = _CheckoutPaymentMode.cash;
  late TextEditingController _cashTenderedController;
  late TextEditingController _discountController;
  final TextEditingController _notesController = TextEditingController();

  // Multi-payment method controllers and exact validation errors
  final Map<String, TextEditingController> _splitControllers = {};
  final Map<String, FocusNode> _splitFocusNodes = {};
  final Map<String, String?> _splitInputErrors = {};
  final TextEditingController _chequeNumberController = TextEditingController();
  final TextEditingController _chequeAmountController = TextEditingController();
  String? _selectedChequeBankId;
  String? _chequeInputError;
  String? _inlineError;

  late Money _tenderedCash;
  String? _cashInputError;
  Customer? _selectedCreditCustomer;
  String? _discountError;

  @override
  void initState() {
    super.initState();

    final posCubit = context.read<PosCubit>();
    final total = posCubit.state.cart.total;
    final precision = total.currency.decimalDigits;
    _tenderedCash = total;
    _cashTenderedController = TextEditingController(
      text: total.majorUnits.toStringAsFixed(precision),
    );
    final discount = posCubit.state.cart.invoiceDiscount;
    _discountController = TextEditingController(
      text: discount.isZero ? '' : discount.majorUnits.toStringAsFixed(precision),
    );

    _selectedCreditCustomer = posCubit.state.selectedCustomer;

    for (final acc in posCubit.state.moneyAccounts) {
      _splitControllers[acc.id] = TextEditingController(text: '0');
      _splitFocusNodes[acc.id] = FocusNode();
    }
  }

  @override
  void dispose() {
    _cashTenderedController.dispose();
    _discountController.dispose();
    _notesController.dispose();
    for (final c in _splitControllers.values) {
      c.dispose();
    }
    for (final f in _splitFocusNodes.values) {
      f.dispose();
    }
    _chequeNumberController.dispose();
    _chequeAmountController.dispose();
    super.dispose();
  }

  void _selectPaymentMode(_CheckoutPaymentMode mode) {
    if (_paymentMode == mode) return;
    setState(() {
      _paymentMode = mode;
      _inlineError = null;
    });
  }

  String _invalidAmountMessage(BuildContext context, Currency currency) =>
      context.tr(
        'أدخل مبلغاً صحيحاً غير سالب (حتى ${currency.decimalDigits} منازل عشرية)',
        'Enter a valid non-negative amount (up to ${currency.decimalDigits} decimal places)',
      );

  String _outOfRangeAmountMessage(BuildContext context) => context.tr(
        'المبلغ أكبر من الحد المسموح',
        'Amount exceeds the allowed limit',
      );

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCubit, PosState>(
      listener: (context, state) {
        if (state.status == PosStatus.checkoutSuccess) {
          Navigator.of(context).pop(true);
        } else if (state.errorMessage != null) {
          setState(() => _inlineError = state.errorMessage);
        }
      },
      builder: (context, state) {
        final semantic = AppSemanticColors.of(context);
        final dark = Theme.of(context).brightness == Brightness.dark;
        final total = state.cart.total;
        final split = _paymentMode == _CheckoutPaymentMode.split
            ? _computeSplitState(state)
            : null;

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (state.status != PosStatus.checkingOut) {
                Navigator.of(context).pop();
              }
            },
          },
          child: Focus(
            autofocus: true,
            child: Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 16,
              ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580, maxHeight: 740),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Pinned Header
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: semantic.successContainer,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Icon(
                          AppIcons.pointOfSale,
                          color: semantic.success,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          context.tr('إتمام وإنهاء الفاتورة', 'Complete Checkout'),
                          style: TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            color: semantic.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: context.tr('إغلاق', 'Close'),
                        icon: const Icon(AppIcons.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Pinned Total Banner
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                        colors: dark
                            ? const [Color(0xFF103F31), Color(0xFF0A2920)]
                            : const [Color(0xFF0A7A5A), Color(0xFF065F46)],
                      ),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      boxShadow: AppShadows.subtle(Theme.of(context).brightness),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            context.tr('المطلوب سداده:', 'Amount Due:'),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text(
                              context.formatMoney(total),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                fontFeatures: AppTypography.tabularFigures,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Keyboard-safe Scrollable Body
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FeatureGate(
                            feature: ValueFeature.replacementCost,
                            capability: AppCapability.createSale,
                            builder: (context, scope) =>
                                ReplacementAlert(scope: scope, cart: state.cart),
                          ),
                          if (state.cart.taxAmount.isPositive) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: semantic.innerTile,
                                borderRadius: BorderRadius.circular(AppRadius.md),
                              ),
                              child: Column(
                                children: [
                                  _summaryRow(
                                    context.tr(
                                      'المجموع قبل الخصم والضريبة',
                                      'Subtotal before discount & tax',
                                    ),
                                    context.formatMoney(state.cart.subtotal),
                                    labelColor: semantic.textSecondary,
                                    valueColor: semantic.textPrimary,
                                  ),
                                  if (state.cart.invoiceDiscount.isPositive) ...[
                                    const SizedBox(height: 2),
                                    _summaryRow(
                                      context.tr(
                                        'خصم الفاتورة',
                                        'Invoice Discount',
                                      ),
                                      '- ${context.formatMoney(state.cart.invoiceDiscount)}',
                                      labelColor: semantic.textSecondary,
                                      valueColor: semantic.danger,
                                    ),
                                  ],
                                  const SizedBox(height: 2),
                                  _summaryRow(
                                    context.tr('الضريبة', 'Tax'),
                                    context.formatMoney(state.cart.taxAmount),
                                    labelColor: semantic.textSecondary,
                                    valueColor: semantic.textPrimary,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          TextField(
                            controller: _discountController,
                            enabled: state.status != PosStatus.checkingOut,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'خصم الفاتورة',
                                'Invoice Discount',
                              ),
                              suffixText: total.currency.localizedSymbol(
                                context.isEnglish,
                              ),
                              errorText: _discountError,
                              isDense: true,
                            ),
                            onChanged: _changeInvoiceDiscount,
                          ),
                          const SizedBox(height: 12),

                          _buildPaymentModeSelector(context),
                          const SizedBox(height: 14),

                          switch (_paymentMode) {
                            _CheckoutPaymentMode.cash => _buildCashTab(
                              context,
                              state,
                            ),
                            _CheckoutPaymentMode.credit => _buildCreditTab(
                              context,
                              state,
                            ),
                            _CheckoutPaymentMode.split => _buildSplitTab(
                              context,
                              state,
                              split!,
                            ),
                          },
                        ],
                      ),
                    ),
                  ),

                  // Pinned Submit Footer
                  const Divider(height: 20),
                  if (_inlineError != null) ...[
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        key: const Key('checkout-inline-error'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: semantic.dangerContainer,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: Border.all(color: semantic.danger),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(AppIcons.error, color: semantic.danger, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _inlineError!,
                                style: TextStyle(
                                  color: semantic.dangerOnContainer,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  switch (_paymentMode) {
                    _CheckoutPaymentMode.cash => _buildCashSubmitButton(
                      context,
                      state,
                    ),
                    _CheckoutPaymentMode.credit => _buildCreditSubmitButton(
                      context,
                      state,
                    ),
                    _CheckoutPaymentMode.split => _buildSplitSubmitButton(
                      context,
                      state,
                      split!,
                    ),
                  },
                  ],
                ),
              ),
            ),
          ),
        ),
        );
      },
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    required Color labelColor,
    required Color valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 12, color: labelColor)),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            color: valueColor,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTypography.tabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentModeSelector(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final options = [
      (
        mode: _CheckoutPaymentMode.cash,
        icon: AppIcons.credit,
        label: context.tr('نقدي', 'Cash'),
        helper: context.tr(
          'الدفع نقداً بالكامل مع حساب الباقي',
          'Pay full amount in cash and calculate change',
        ),
      ),
      (
        mode: _CheckoutPaymentMode.credit,
        icon: AppIcons.wallet,
        label: context.tr('آجل', 'Credit'),
        helper: context.tr(
          'تسجيل الفاتورة على حساب عميل مسجل',
          'Post invoice balance to a registered customer',
        ),
      ),
      (
        mode: _CheckoutPaymentMode.split,
        icon: AppIcons.exchange,
        label: context.tr('مقسّم', 'Split Pay'),
        helper: context.tr(
          'توزيع المبلغ على أكثر من حساب أو شيك معلق',
          'Allocate across multiple accounts or a pending cheque',
        ),
      ),
    ];

    final activeOption = options.firstWhere((o) => o.mode == _paymentMode);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final useStacked = constraints.maxWidth < 280 || textScale > 1.35;
        final showInlineIcon = constraints.maxWidth >= 380;

        if (useStacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < options.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _buildStackedModeTile(
                  semantic: semantic,
                  icon: options[i].icon,
                  label: options[i].label,
                  helper: options[i].helper,
                  selected: options[i].mode == _paymentMode,
                  onTap: () => _selectPaymentMode(options[i].mode),
                ),
              ],
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: semantic.innerTile,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: semantic.cardBorder),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < options.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: _buildSegmentedModeButton(
                        semantic: semantic,
                        icon: options[i].icon,
                        label: options[i].label,
                        showIcon: showInlineIcon,
                        selected: options[i].mode == _paymentMode,
                        onTap: () => _selectPaymentMode(options[i].mode),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              activeOption.helper,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: semantic.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSegmentedModeButton({
    required AppSemanticColors semantic,
    required IconData icon,
    required String label,
    required bool showIcon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final borderRadius = BorderRadius.circular(AppRadius.sm);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? semantic.cardBackground : Colors.transparent,
        borderRadius: borderRadius,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          focusColor: semantic.success.withValues(alpha: 0.14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(
                color: selected ? semantic.success : Colors.transparent,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (showIcon) ...[
                  Icon(
                    icon,
                    size: 16,
                    color: selected
                        ? semantic.successOnContainer
                        : semantic.textPrimary,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                      color: selected
                          ? semantic.successOnContainer
                          : semantic.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStackedModeTile({
    required AppSemanticColors semantic,
    required IconData icon,
    required String label,
    required String helper,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final borderRadius = BorderRadius.circular(AppRadius.md);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? semantic.successContainer : semantic.cardBackground,
        borderRadius: borderRadius,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          focusColor: semantic.success.withValues(alpha: 0.16),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(
                color: selected ? semantic.success : semantic.cardBorder,
                width: selected ? 1.8 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    icon,
                    size: 20,
                    color: selected ? semantic.success : semantic.textSecondary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: selected
                              ? semantic.successOnContainer
                              : semantic.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        helper,
                        style: TextStyle(
                          fontSize: 12,
                          color: selected
                              ? semantic.successOnContainer
                              : semantic.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _changeInvoiceDiscount(String input) {
    final cubit = context.read<PosCubit>();
    final cart = cubit.state.cart;
    final currency = cart.subtotal.currency;
    final precision = currency.decimalDigits;
    Money discount;
    try {
      discount =
          parseOptionalNonNegativeMoney(input, currency: currency) ??
          Money.zero(currency: currency);
    } on RangeError {
      setState(() => _discountError = _outOfRangeAmountMessage(context));
      return;
    } on ArgumentError {
      setState(
        () => _discountError = context.tr(
          'أدخل قيمة خصم صحيحة',
          'Enter a valid discount amount',
        ),
      );
      return;
    }
    if (discount > cart.quotedSubtotal) {
      setState(
        () => _discountError = context.tr(
          'الخصم أكبر من إجمالي الأصناف',
          'Discount exceeds items subtotal',
        ),
      );
      return;
    }
    final useExactTender = _tenderedCash == cart.total;
    cubit.applyInvoiceDiscount(discount);
    setState(() {
      _discountError = null;
      if (useExactTender) {
        _tenderedCash = cubit.state.cart.total;
        _cashInputError = null;
        _cashTenderedController.text = _tenderedCash.majorUnits.toStringAsFixed(
          precision,
        );
      }
    });
  }

  // ==========================================
  // 1. CASH PAYMENT MODE
  // ==========================================
  Widget _buildCashTab(BuildContext context, PosState state) {
    final semantic = AppSemanticColors.of(context);
    final total = state.cart.total;
    final change = _tenderedCash - total;
    final isSufficient = change >= Money.zero(currency: total.currency);
    final currencySymbol = total.currency.localizedSymbol(context.isEnglish);
    final precision = total.currency.decimalDigits;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr(
            'المبلغ المستلم من العميل:',
            'Amount received from customer:',
          ),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _cashTenderedController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            fontFeatures: AppTypography.tabularFigures,
          ),
          decoration: InputDecoration(
            suffixText: currencySymbol,
            prefixIcon: const Icon(AppIcons.credit),
            errorText: _cashInputError,
          ),
          onChanged: (val) {
            try {
              final parsed = parseOptionalNonNegativeMoney(
                val,
                currency: total.currency,
              );
              setState(() {
                _tenderedCash = parsed ?? Money.zero(currency: total.currency);
                _cashInputError = null;
                _inlineError = null;
              });
            } on RangeError {
              setState(() {
                _cashInputError = _outOfRangeAmountMessage(context);
              });
            } on ArgumentError {
              setState(() {
                _cashInputError = _invalidAmountMessage(context, total.currency);
              });
            }
          },
        ),
        const SizedBox(height: 12),

        // Quick Denomination Chips
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ActionChip(
              label: Text(context.tr('المبلغ بالضبط', 'Exact Amount')),
              backgroundColor: semantic.successContainer,
              labelStyle: TextStyle(
                color: semantic.successOnContainer,
                fontWeight: FontWeight.bold,
              ),
              onPressed: () {
                setState(() {
                  _tenderedCash = total;
                  _cashInputError = null;
                  _cashTenderedController.text = total.majorUnits
                      .toStringAsFixed(precision);
                });
              },
            ),
            ...[50, 100, 200, 500]
                .where((d) => d >= total.majorUnits)
                .map((denomination) {
                  return ActionChip(
                    label: Text('$denomination $currencySymbol'),
                    onPressed: () {
                      setState(() {
                        _tenderedCash = Money.fromMajor(
                          denomination,
                          currency: total.currency,
                        );
                        _cashInputError = null;
                        _cashTenderedController.text = denomination.toString();
                      });
                    },
                  );
                }),
          ],
        ),
        const SizedBox(height: 14),

        // Change / Shortfall Indicator Banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _cashInputError != null
                ? semantic.dangerContainer
                : (isSufficient
                      ? semantic.successContainer
                      : semantic.dangerContainer),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: _cashInputError != null
                  ? semantic.danger
                  : (isSufficient ? semantic.success : semantic.danger),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      _cashInputError != null || !isSufficient
                          ? AppIcons.error
                          : AppIcons.success,
                      color: _cashInputError != null || !isSufficient
                          ? semantic.danger
                          : semantic.success,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _cashInputError != null
                            ? context.tr(
                                'تحقق من المبلغ المستلم',
                                'Check the received amount',
                              )
                            : (isSufficient
                                  ? context.tr('الباقي للعميل:', 'Change due:')
                                  : context.tr(
                                      'النقص المطلوب استكماله:',
                                      'Shortfall remaining:',
                                    )),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _cashInputError != null || !isSufficient
                              ? semantic.dangerOnContainer
                              : semantic.successOnContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_cashInputError == null) ...[
                const SizedBox(width: 8),
                Text(
                  isSufficient
                      ? context.formatMoney(change)
                      : '- ${context.formatMoney(change.abs())}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    fontFeatures: AppTypography.tabularFigures,
                    color: isSufficient
                        ? semantic.successOnContainer
                        : semantic.dangerOnContainer,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCashSubmitButton(BuildContext context, PosState state) {
    final semantic = AppSemanticColors.of(context);
    final total = state.cart.total;
    final change = _tenderedCash - total;
    final isSufficient =
        _cashInputError == null && change >= Money.zero(currency: total.currency);

    return FilledButton.icon(
      icon: state.status == PosStatus.checkingOut
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                color: semantic.cardBackground,
                strokeWidth: 2,
              ),
            )
          : const Icon(AppIcons.success),
      label: Text(
        context.tr(
          'إتمام الدفع وتسجيل الفاتورة',
          'Complete Payment & Save Invoice',
        ),
        textAlign: TextAlign.center,
      ),
      onPressed:
          (isSufficient &&
              _discountError == null &&
              state.status != PosStatus.checkingOut)
          ? () {
              context.read<PosCubit>().checkoutCash(
                tenderedAmount: _tenderedCash,
                requestApproval: widget.requestApproval,
              );
            }
          : null,
    );
  }

  // ==========================================
  // 2. CREDIT PAYMENT MODE
  // ==========================================
  bool _isGeneralCashCustomer(PosState state) {
    return state.customers.any(
          (c) => c.id == state.cart.customerId && c.isWalkIn,
        ) &&
        _selectedCreditCustomer == null;
  }

  Widget _buildCreditTab(BuildContext context, PosState state) {
    final semantic = AppSemanticColors.of(context);
    final isGeneralCash = _isGeneralCashCustomer(state);
    final currency = state.cart.total.currency;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isGeneralCash) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: semantic.warningContainer,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: semantic.warning),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(AppIcons.warning, color: semantic.warning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.tr(
                      'البيع بالآجل يتطلب اختيار عميل مسجل لإضافة الدين إلى حسابه.',
                      'Credit sales require selecting a registered customer to post the balance to their account.',
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      color: semantic.warningOnContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            context.tr('اختر العميل:', 'Select customer:'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<Customer>(
            initialValue: _selectedCreditCustomer,
            isExpanded: true,
            hint: Text(
              context.tr('اختر من قائمة العملاء', 'Choose from customers'),
            ),
            items: state.customers.where((c) => !c.isWalkIn).map((c) {
              return DropdownMenuItem(
                value: c,
                child: Text(
                  '${c.name} (${context.formatMoney(c.currentBalance)})',
                  overflow: TextOverflow.ellipsis,
                ),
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
                    Expanded(
                      child: Text(
                        context.tr('اسم العميل:', 'Customer name:'),
                        style: TextStyle(color: semantic.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        state.cart.localizedCustomerName(context.isEnglish),
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: semantic.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('الرصيد الحالي:', 'Current balance:'),
                        style: TextStyle(color: semantic.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      context.formatMoney(
                        state.selectedCustomer?.currentBalance ??
                            Money.zero(currency: currency),
                      ),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('حد الائتمان:', 'Credit limit:'),
                        style: TextStyle(color: semantic.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      state.selectedCustomer?.creditLimit != null
                          ? context.formatMoney(
                              state.selectedCustomer!.creditLimit!,
                            )
                          : context.tr('غير محدد', 'Not set'),
                      style: TextStyle(
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.textSecondary,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        context.tr(
                          'الرصيد المتوقع بعد الفاتورة:',
                          'Projected balance after invoice:',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      context.formatMoney(
                        (state.selectedCustomer?.currentBalance ??
                                Money.zero(currency: currency)) +
                            state.cart.total,
                      ),
                      style: TextStyle(
                        color: semantic.danger,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        fontFeatures: AppTypography.tabularFigures,
                      ),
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
          decoration: InputDecoration(
            labelText: context.tr(
              'ملاحظات الفاتورة أو استحقاق الدين (اختياري)',
              'Invoice notes / due details (optional)',
            ),
            prefixIcon: const Icon(AppIcons.edit),
          ),
        ),
      ],
    );
  }

  Widget _buildCreditSubmitButton(BuildContext context, PosState state) {
    final semantic = AppSemanticColors.of(context);
    final isGeneralCash = _isGeneralCashCustomer(state);

    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: semantic.warning,
        foregroundColor: semantic.warningContainer,
      ),
      icon: state.status == PosStatus.checkingOut
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                color: semantic.warningContainer,
                strokeWidth: 2,
              ),
            )
          : const Icon(AppIcons.sales),
      label: Text(
        context.tr(
          'تسجيل الفاتورة على حساب العميل (آجل)',
          'Post Invoice to Customer Account (Credit)',
        ),
        textAlign: TextAlign.center,
      ),
      onPressed:
          (!isGeneralCash &&
              _discountError == null &&
              state.status != PosStatus.checkingOut)
          ? () {
              context.read<PosCubit>().checkoutCredit(
                notes: _notesController.text.trim(),
                requestApproval: widget.requestApproval,
              );
            }
          : null,
    );
  }

  // ==========================================
  // 3. SPLIT MULTI-PAYMENT MODE
  // ==========================================
  _SplitComputation _computeSplitState(PosState state) {
    final total = state.cart.total;
    final currency = total.currency;
    final accountAmounts = <String, Money>{};
    var totalAllocated = Money.zero(currency: currency);
    var hasInvalidInput = false;

    for (final account in state.moneyAccounts) {
      final controller = _splitControllers.putIfAbsent(
        account.id,
        () => TextEditingController(text: '0'),
      );
      _splitFocusNodes.putIfAbsent(account.id, FocusNode.new);
      try {
        final parsed =
            parseOptionalNonNegativeMoney(controller.text, currency: currency) ??
            Money.zero(currency: currency);
        accountAmounts[account.id] = parsed;
        totalAllocated += parsed;
      } on RangeError {
        hasInvalidInput = true;
      } on ArgumentError {
        hasInvalidInput = true;
      }
    }

    final bankAccounts = state.moneyAccounts
        .where((a) => a.type == MoneyAccountType.bank)
        .toList();
    final selectedCustomer = state.selectedCustomer;
    final canAddCheque =
        bankAccounts.isNotEmpty &&
        selectedCustomer != null &&
        !selectedCustomer.isWalkIn;
    if (canAddCheque &&
        (_selectedChequeBankId == null ||
            !bankAccounts.any((b) => b.id == _selectedChequeBankId))) {
      _selectedChequeBankId = bankAccounts.first.id;
    }

    var effectiveChequeAmount = Money.zero(currency: currency);
    if (canAddCheque) {
      try {
        final parsedCheque =
            parseOptionalNonNegativeMoney(
              _chequeAmountController.text,
              currency: currency,
            ) ??
            Money.zero(currency: currency);
        if (parsedCheque.isPositive) {
          effectiveChequeAmount = parsedCheque;
        }
      } on RangeError {
        hasInvalidInput = true;
      } on ArgumentError {
        hasInvalidInput = true;
      }
    }

    final totalCovered = totalAllocated + effectiveChequeAmount;
    final remaining = total - totalCovered;

    return _SplitComputation(
      accountAmounts: accountAmounts,
      totalAllocated: totalAllocated,
      bankAccounts: bankAccounts,
      canAddCheque: canAddCheque,
      effectiveChequeAmount: effectiveChequeAmount,
      totalCovered: totalCovered,
      remaining: remaining,
      hasInvalidInput: hasInvalidInput,
    );
  }

  void _onSplitAccountChanged(
    String accountId,
    String value,
    Currency currency,
  ) {
    String? error;
    try {
      parseOptionalNonNegativeMoney(value, currency: currency);
    } on RangeError {
      error = _outOfRangeAmountMessage(context);
    } on ArgumentError {
      error = _invalidAmountMessage(context, currency);
    }
    setState(() {
      _splitInputErrors[accountId] = error;
      _inlineError = null;
    });
  }

  void _onChequeAmountChanged(String value, Currency currency) {
    String? error;
    try {
      parseOptionalNonNegativeMoney(value, currency: currency);
    } on RangeError {
      error = _outOfRangeAmountMessage(context);
    } on ArgumentError {
      error = _invalidAmountMessage(context, currency);
    }
    setState(() {
      _chequeInputError = error;
      _inlineError = null;
    });
  }

  Widget _buildSplitTab(
    BuildContext context,
    PosState state,
    _SplitComputation split,
  ) {
    final semantic = AppSemanticColors.of(context);
    final currency = state.cart.total.currency;
    final currencySymbol = currency.localizedSymbol(context.isEnglish);

    final Color bannerBg;
    final Color bannerBorder;
    final Color bannerFg;
    final String bannerText;
    final String? bannerAmount;

    if (split.hasInvalidInput) {
      bannerBg = semantic.dangerContainer;
      bannerBorder = semantic.danger;
      bannerFg = semantic.dangerOnContainer;
      bannerText = context.tr(
        'تحقق من صحة المبالغ المدخلة قبل التأكيد',
        'Check the entered amounts before confirming',
      );
      bannerAmount = null;
    } else if (split.isExact) {
      bannerBg = semantic.successContainer;
      bannerBorder = semantic.success;
      bannerFg = semantic.successOnContainer;
      bannerText = context.tr(
        'تم توزيع المبلغ بالكامل',
        'Total fully allocated',
      );
      bannerAmount = context.formatMoney(Money.zero(currency: currency));
    } else if (split.isOverAllocated) {
      bannerBg = semantic.dangerContainer;
      bannerBorder = semantic.danger;
      bannerFg = semantic.dangerOnContainer;
      bannerText = context.tr(
        'المبلغ الموزع يتجاوز إجمالي الفاتورة بـ:',
        'Allocated amount exceeds invoice total by:',
      );
      bannerAmount = '+ ${context.formatMoney(split.remaining.abs())}';
    } else {
      bannerBg = semantic.warningContainer;
      bannerBorder = semantic.warning;
      bannerFg = semantic.warningOnContainer;
      bannerText = context.tr(
        'المتبقي للتوزيع أو كدين آجل:',
        'Remaining to allocate or credit:',
      );
      bannerAmount = context.formatMoney(split.remaining);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr(
            'توزيع المبلغ على طرق الدفع:',
            'Allocate amount across payment methods:',
          ),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 10),

        ...state.moneyAccounts.map((account) {
          final controller = _splitControllers.putIfAbsent(
            account.id,
            () => TextEditingController(text: '0'),
          );
          final focusNode = _splitFocusNodes.putIfAbsent(
            account.id,
            FocusNode.new,
          );
          final icon = account.type == MoneyAccountType.cash
              ? AppIcons.credit
              : (account.type == MoneyAccountType.bank
                    ? AppIcons.treasury
                    : AppIcons.smartphone);

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final stack = constraints.maxWidth < 290 || textScale > 1.45;
                final field = TextField(
                  controller: controller,
                  focusNode: focusNode,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(
                    fontFeatures: AppTypography.tabularFigures,
                  ),
                  decoration: InputDecoration(
                    labelText: stack ? account.name : null,
                    suffixText: currencySymbol,
                    errorText: _splitInputErrors[account.id],
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  onChanged: (val) =>
                      _onSplitAccountChanged(account.id, val, currency),
                );
                if (stack) {
                  return field;
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Icon(icon, color: semantic.textSecondary, size: 22),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          account.name,
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: field),
                  ],
                );
              },
            ),
          );
        }),

        if (split.canAddCheque) ...[
          const Divider(height: 20),
          Text(
            context.tr(
              'إضافة شيك معلق (غير محصل بعد — يبقى على حساب العميل حتى صرفه):',
              'Add a pending cheque (uncollected — stays on customer balance until cleared):',
            ),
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
            decoration: InputDecoration(
              labelText: context.tr(
                'الحساب البنكي للشيك',
                'Cheque Bank Account',
              ),
              isDense: true,
            ),
            items: split.bankAccounts
                .map((b) => DropdownMenuItem(value: b.id, child: Text(b.name)))
                .toList(),
            onChanged: (v) => setState(() => _selectedChequeBankId = v),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final stack = constraints.maxWidth < 340 || textScale > 1.35;
              final numberField = TextField(
                key: const Key('split-cheque-number-field'),
                controller: _chequeNumberController,
                decoration: InputDecoration(
                  labelText: context.tr('رقم الشيك', 'Cheque Number'),
                  isDense: true,
                ),
                onChanged: (_) => setState(() => _inlineError = null),
              );
              final amountField = TextField(
                key: const Key('split-cheque-amount-field'),
                controller: _chequeAmountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: const TextStyle(
                  fontFeatures: AppTypography.tabularFigures,
                ),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'قيمة الشيك المعلق',
                    'Pending Cheque Amount',
                  ),
                  suffixText: currencySymbol,
                  errorText: _chequeInputError,
                  isDense: true,
                ),
                onChanged: (val) => _onChequeAmountChanged(val, currency),
              );
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    numberField,
                    const SizedBox(height: 8),
                    amountField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: numberField),
                  const SizedBox(width: 8),
                  Expanded(child: amountField),
                ],
              );
            },
          ),
        ],

        const SizedBox(height: 12),
        Container(
          key: const Key('split-allocation-summary'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bannerBg,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: bannerBorder),
          ),
          child: Column(
            children: [
              if (split.effectiveChequeAmount.isPositive)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          context.tr(
                            'شيك معلق (يُضاف للآجل حتى تحصيله):',
                            'Pending cheque (remains on credit until cleared):',
                          ),
                          style: TextStyle(fontSize: 12, color: bannerFg),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        context.formatMoney(split.effectiveChequeAmount),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTypography.tabularFigures,
                          color: bannerFg,
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      bannerText,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: bannerFg,
                      ),
                    ),
                  ),
                  if (bannerAmount != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      bannerAmount,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        fontFeatures: AppTypography.tabularFigures,
                        color: bannerFg,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSplitSubmitButton(
    BuildContext context,
    PosState state,
    _SplitComputation split,
  ) {
    final semantic = AppSemanticColors.of(context);
    final total = state.cart.total;
    final canSubmit =
        !split.hasInvalidInput &&
        split.totalCovered <= total &&
        (!split.effectiveChequeAmount.isPositive ||
            (_chequeNumberController.text.trim().isNotEmpty &&
                _selectedChequeBankId != null)) &&
        _discountError == null &&
        state.status != PosStatus.checkingOut;

    return FilledButton.icon(
      icon: state.status == PosStatus.checkingOut
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                color: semantic.cardBackground,
                strokeWidth: 2,
              ),
            )
          : const Icon(AppIcons.success),
      label: Text(
        context.tr('تأكيد الدفع المتعدد', 'Confirm Split Payment'),
        textAlign: TextAlign.center,
      ),
      onPressed: canSubmit
          ? () {
              final isWalkIn =
                  state.selectedCustomer == null ||
                  state.selectedCustomer!.isWalkIn;
              if (isWalkIn && split.remaining.isPositive) {
                setState(() {
                  _inlineError = context.tr(
                    'المبلغ غير مكتمل: يتبقى ${context.formatMoney(split.remaining)} يجب توزيعها للعميل النقدي.',
                    'Unmet balance: ${context.formatMoney(split.remaining)} remaining must be allocated for a walk-in customer.',
                  );
                });
                if (state.moneyAccounts.isNotEmpty) {
                  _splitFocusNodes[state.moneyAccounts.first.id]?.requestFocus();
                }
                return;
              }
              setState(() => _inlineError = null);
              final payments = <SalePayment>[];
              for (final acc in state.moneyAccounts) {
                final amount = split.accountAmounts[acc.id];
                if (amount != null && amount.isPositive) {
                  final method = acc.type == MoneyAccountType.cash
                      ? PaymentMethod.cash
                      : (acc.type == MoneyAccountType.bank
                            ? PaymentMethod.bankTransfer
                            : ((acc.name.contains(
                                        PaymentMethod.instapay.localizedName(
                                          false,
                                        ),
                                      ) ||
                                      acc.name.toLowerCase().contains(
                                        PaymentMethod.instapay.englishName
                                            .toLowerCase(),
                                      ))
                                  ? PaymentMethod.instapay
                                  : PaymentMethod.wallet));

                  payments.add(
                    SalePayment(
                      id: '',
                      merchantId: '',
                      branchId: '',
                      saleId: '',
                      moneyAccountId: acc.id,
                      amount: amount,
                      paymentMethod: method,
                      createdAt: DateTime.now(),
                    ),
                  );
                }
              }
              final pendingCheque =
                  split.effectiveChequeAmount.isPositive &&
                      _selectedChequeBankId != null
                  ? PendingChequePayment(
                      bankAccountId: _selectedChequeBankId!,
                      chequeNumber: _chequeNumberController.text.trim(),
                      amount: split.effectiveChequeAmount,
                    )
                  : null;
              context.read<PosCubit>().checkoutSplit(
                payments: payments,
                pendingCheque: pendingCheque,
                requestApproval: widget.requestApproval,
              );
            }
          : null,
    );
  }
}
