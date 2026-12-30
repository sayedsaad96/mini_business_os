import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../inventory/presentation/widgets/roll_cut_picker.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/checkout_approval_required.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../domain/models/return_enums.dart';
import '../cubit/exchange_cubit.dart';
import '../cubit/exchange_state.dart';
import '../widgets/return_quantity_button.dart';

class ExchangeScreen extends StatelessWidget {
  final String? saleId;

  const ExchangeScreen({super.key, this.saleId});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ExchangeCubit>(
      create: (_) => getIt<ExchangeCubit>(),
      child: _ExchangeScreenView(saleId: saleId),
    );
  }
}

class _ExchangeScreenView extends StatefulWidget {
  final String? saleId;

  const _ExchangeScreenView({this.saleId});

  @override
  State<_ExchangeScreenView> createState() => _ExchangeScreenViewState();
}

class _ExchangeScreenViewState extends State<_ExchangeScreenView> {
  String? _merchantId;
  String? _branchId;
  ModalRoute<dynamic>? _approvalRoute;

  @override
  void dispose() {
    final route = _approvalRoute;
    if (route != null && route.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  Future<String?> _requestApproval(PostingApprovalRequired review, {bool checkout = false}) async {
    if (!mounted) return null;
    final auth = getIt<StaffAuthService>();
    final sessionId = review.context.sessionId;
    if (auth.activeSession?.id != sessionId) return null;
    try {
      final result = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          final route = ModalRoute.of(dialogContext);
          _approvalRoute = route;
          void dismiss() {
            if (auth.activeSession?.id != sessionId && route != null && route.isActive) {
              route.navigator?.removeRoute(route);
            }
          }

          if (auth.activeSession?.id != sessionId) {
            WidgetsBinding.instance.addPostFrameCallback((_) => dismiss());
            return const SizedBox.shrink();
          }
          return BlocListener<StaffAuthCubit, StaffAuthState>(
            bloc: getIt<StaffAuthCubit>(),
            listener: (_, _) => dismiss(),
            child: checkout
                ? ManagerOverrideDialog.forCheckout(review as CheckoutApprovalRequired)
                : ManagerOverrideDialog.forReturn(review),
          );
        },
      );
      return mounted && auth.activeSession?.id == sessionId ? result : null;
    } finally {
      _approvalRoute = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final actRepo = getIt<ActivationRepository>();
    final device = await actRepo.getActiveDevice();
    final branchId = device?.branchId;

    if (!mounted || device == null || branchId == null) return;
    final merchantId = device.merchantId;
    setState(() {
      _merchantId = merchantId;
      _branchId = branchId;
    });

    final cubit = context.read<ExchangeCubit>();
    await cubit.loadPrerequisites(merchantId: merchantId, branchId: branchId, sourceSaleId: widget.saleId);
  }

  void _showAddProductSheet(BuildContext context) {
    if (_merchantId == null || _branchId == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return _ProductSearchSheet(
          merchantId: _merchantId!,
          branchId: _branchId!,
          onProductSelected: (product) {
            context.read<ExchangeCubit>().addReplacementProduct(product);
            Navigator.pop(sheetContext);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ExchangeCubit, ExchangeState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
        }
        if (state.isSuccess) {
          showAppSnackBar(
            context,
            context.tr(
              'تم إتمام عملية الاستبدال وتحديث المخزون بنجاح',
              'Exchange completed and inventory updated successfully',
            ),
            type: AppSnackBarType.success,
          );
          context.pop(true);
        }
      },
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            title: AppBarTitle(
              icon: AppIcons.exchange,
              title: context.tr('عملية استبدال أصناف', 'Item Exchange'),
              tone: AppTone.info,
            ),
          ),
          body: AppSwitcher(
            child: state.isLoading
                ? const LoadingView(items: 6, key: ValueKey('exchange-loading'))
                : KeyedSubtree(
                    key: const ValueKey('exchange-content'),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: PageContainer(
                        maxWidth: 760,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            StaggeredEntrance(index: 0, child: _buildPartyHeader(state)),
                            const SizedBox(height: 16),
                            StaggeredEntrance(index: 1, child: _buildReturnedSection(context, state)),
                            const SizedBox(height: 16),
                            StaggeredEntrance(index: 2, child: _buildReplacementSection(context, state)),
                            const SizedBox(height: 16),
                            StaggeredEntrance(index: 3, child: _buildFinancialDeltaCard(context, state)),
                            const SizedBox(height: 24),
                            _buildSubmitButton(context, state),
                            const SizedBox(height: 24),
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

  Widget _buildPartyHeader(ExchangeState state) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: semantic.infoContainer,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(AppIcons.exchange, color: semantic.info),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr(
                    'استبدال صنف بآخر مع تسوية الفارق المالي',
                    'Exchange one item for another and settle the difference',
                  ),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: semantic.textPrimary),
                ),
                Text(
                  context.tr(
                    'العميل: ${state.customerName ?? 'عميل نقدي'}',
                    'Customer: ${state.customerName ?? 'Walk-in Customer'}',
                  ),
                  style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReturnedSection(BuildContext context, ExchangeState state) {
    final semantic = AppSemanticColors.of(context);
    final cubit = context.read<ExchangeCubit>();
    final returnedItems = state.cart.returnedItems;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.returns, color: semantic.danger, size: 20),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        context.tr('١. الأصناف المرتجعة المستلمة', '1. Returned Items Received'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: semantic.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  context.tr(
                    'الإجمالي: ${context.formatMoney(state.cart.returnTotal)}',
                    'Total: ${context.formatMoney(state.cart.returnTotal)}',
                  ),
                  style: TextStyle(fontWeight: FontWeight.bold, color: semantic.danger, fontSize: 14),
                ),
                if (state.cart.returnTax.isPositive)
                  Text(
                    context.tr(
                      'تشمل ضريبة ${context.formatMoney(state.cart.returnTax)}',
                      'Includes tax ${context.formatMoney(state.cart.returnTax)}',
                    ),
                    style: TextStyle(color: semantic.textSecondary, fontSize: 12),
                  ),
              ],
            ),
            const Divider(height: 20),
            if (returnedItems.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: EmptyStateView(
                  icon: AppIcons.returns,
                  title: context.tr('لا توجد أصناف مرتجعة محددة', 'No returned items selected'),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: returnedItems.length,
                separatorBuilder: (_, _) => const Divider(height: 16),
                itemBuilder: (context, index) {
                  final item = returnedItems[index];
                  final isDamaged = item.condition == ReturnCondition.damaged;

                  return AdaptiveDetails(
                    details: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.productName,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: semantic.textPrimary,
                          ),
                        ),
                        if (item.sourceInvoiceItemId != null)
                          ReturnQuantityButton(
                            quantity: item.quantity,
                            unitName: item.unitName,
                            onChanged: state.isSubmitting
                                ? null
                                : (quantity) => cubit.updateReturnedQuantity(item.id, quantity),
                          )
                        else
                          Text(
                            '${item.quantity.toDisplayString()} ${item.unitName} × ${context.formatMoney(item.unitPrice)}',
                            style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                          ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            ChoiceChip(
                              label: Text(
                                ReturnCondition.resaleable.localizedName(context.isEnglish),
                                style: const TextStyle(fontSize: 10),
                              ),
                              selected: !isDamaged,
                              selectedColor: semantic.successContainer,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) {
                                cubit.toggleReturnedItemCondition(index, ReturnCondition.resaleable);
                              },
                            ),
                            ChoiceChip(
                              label: Text(
                                ReturnCondition.damaged.localizedName(context.isEnglish),
                                style: const TextStyle(fontSize: 10),
                              ),
                              selected: isDamaged,
                              selectedColor: semantic.dangerContainer,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) {
                                cubit.toggleReturnedItemCondition(index, ReturnCondition.damaged);
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                    trailing: Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.formatMoney(item.totalAmount),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: semantic.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: Icon(AppIcons.delete, color: semantic.danger, size: 20),
                          onPressed: () => cubit.removeReturnedItem(index),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplacementSection(BuildContext context, ExchangeState state) {
    final semantic = AppSemanticColors.of(context);
    final cubit = context.read<ExchangeCubit>();
    final replacementItems = state.cart.replacementItems;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.cart, color: semantic.success, size: 20),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        context.tr('٢. الأصناف البديلة الجديدة', '2. New Replacement Items'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: semantic.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  context.tr(
                    'الإجمالي: ${context.formatMoney(state.cart.replacementTotal)}',
                    'Total: ${context.formatMoney(state.cart.replacementTotal)}',
                  ),
                  style: TextStyle(fontWeight: FontWeight.bold, color: semantic.success, fontSize: 14),
                ),
              ],
            ),
            const Divider(height: 20),
            if (replacementItems.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: EmptyStateView(
                  icon: AppIcons.cart,
                  title: context.tr(
                    'يرجى اختيار صنف بديل من الكتالوج',
                    'Please select a replacement item from the catalog',
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: replacementItems.length,
                separatorBuilder: (_, _) => const Divider(height: 16),
                itemBuilder: (context, index) {
                  final item = replacementItems[index];

                  return AdaptiveDetails(
                    details: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.productName,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: semantic.textPrimary,
                          ),
                        ),
                        RollCutPicker(
                          productId: item.productId,
                          length: item.totalBaseQuantity,
                          editable: item.baseUnitMultiplier == 1,
                          selected: item.rollSelection,
                          reserved: {
                            for (final other in replacementItems)
                              if (other.id != item.id && other.rollSelection != null)
                                other.rollSelection!.rollId,
                          },
                          onSelect: (choice) => cubit.updateReplacementQuantity(
                            index,
                            item.baseUnitMultiplier == 1
                                ? Quantity(choice.lengthRaw, scale: choice.scale)
                                : item.quantity,
                            roll: choice,
                            expected: item,
                          ),
                        ),
                        Text(
                          context.tr(
                            'سعر البيع: ${context.formatMoney(item.unitPrice)} • ${item.unitName}',
                            'Sale Price: ${context.formatMoney(item.unitPrice)} • ${item.unitName}',
                          ),
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        ),
                      ],
                    ),
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Qty controls
                        Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: semantic.cardBorder),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(AppIcons.remove, size: 14, color: semantic.textSecondary),
                                visualDensity: VisualDensity.compact,
                                onPressed: item.quantity.toDouble() > 1
                                    ? () {
                                        final newRaw = item.quantity.rawValue - (1 * item.quantity.scale);
                                        cubit.updateReplacementQuantity(
                                          index,
                                          Quantity(newRaw, scale: item.quantity.scale),
                                        );
                                      }
                                    : null,
                              ),
                              Flexible(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(
                                    item.quantity.toDisplayString(),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: semantic.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(AppIcons.add, size: 14, color: semantic.textSecondary),
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  final newRaw = item.quantity.rawValue + (1 * item.quantity.scale);
                                  cubit.updateReplacementQuantity(
                                    index,
                                    Quantity(newRaw, scale: item.quantity.scale),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                context.formatMoney(item.totalPrice),
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: semantic.success,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              icon: Icon(AppIcons.delete, color: semantic.danger, size: 20),
                              onPressed: () => cubit.removeReplacementItem(index),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(AppIcons.add, size: 18),
              label: Text(context.tr('إضافة صنف بديل من الكتالوج', 'Add Replacement Item from Catalog')),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => _showAddProductSheet(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinancialDeltaCard(BuildContext context, ExchangeState state) {
    final semantic = AppSemanticColors.of(context);
    final cubit = context.read<ExchangeCubit>();
    final netDiff = state.cart.netDifference; // replacementTotal - returnTotal
    final isCustomerPays = netDiff.minorUnits > 0;
    final isRefundToCustomer = netDiff.minorUnits < 0;
    final hasSelectedAccount = state.moneyAccounts.any(
      (account) => account.id == state.selectedMoneyAccountId,
    );

    Color cardBg = semantic.cardBackground;
    Color borderColor = semantic.cardBorder;
    String titleText = context.tr('استبدال متكافئ (بدون فارق نقدي)', 'Even Exchange (No cash difference)');
    String valueText = context.formatMoney(netDiff);
    Color valueColor = semantic.textPrimary;

    if (isCustomerPays) {
      cardBg = semantic.successContainer;
      borderColor = semantic.success;
      titleText = context.tr('مبلغ مطلوب تحصيله من العميل (فارق)', 'Amount due from customer (difference)');
      valueText = '+${context.formatMoney(netDiff)}';
      valueColor = semantic.success;
    } else if (isRefundToCustomer) {
      cardBg = semantic.warningContainer;
      borderColor = semantic.warning;
      titleText = context.tr('مبلغ مسترد للعميل من المحل (فارق)', 'Amount refunded to customer (difference)');
      valueText = '-${context.formatMoney(netDiff.abs())}';
      valueColor = semantic.warning;
    }

    return Card(
      elevation: 0,
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('٣. صافي الفارق المالي', '3. Net Financial Difference'),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: semantic.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(titleText, style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                  ],
                ),
                Text(
                  valueText,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: valueColor),
                ),
              ],
            ),
            if (state.cart.sourceDebtApplied.minorUnits > 0) ...[
              const SizedBox(height: 8),
              Text(
                context.tr(
                  'مبلغ مسدد من مديونية الفاتورة الأصلية: ${context.formatMoney(state.cart.sourceDebtApplied)}',
                  'Applied to original invoice balance: ${context.formatMoney(state.cart.sourceDebtApplied)}',
                ),
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
            ],
            if (isCustomerPays) ...[
              const Divider(height: 20),
              Text(
                context.tr('طريقة دفع الفارق:', 'Difference Payment Method:'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: semantic.textPrimary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(context.tr('نقداً', 'Cash')),
                    selected: state.paymentMethod == PaymentMethod.cash,
                    onSelected: (_) => cubit.setPaymentMethod(PaymentMethod.cash),
                  ),
                  ChoiceChip(
                    label: Text(context.tr('بطاقة بنكية', 'Bank Card')),
                    selected: state.paymentMethod == PaymentMethod.card,
                    onSelected: (_) => cubit.setPaymentMethod(PaymentMethod.card),
                  ),
                  ChoiceChip(
                    label: Text(PaymentMethod.instapay.localizedName(context.isEnglish)),
                    selected: state.paymentMethod == PaymentMethod.instapay,
                    onSelected: (_) => cubit.setPaymentMethod(PaymentMethod.instapay),
                  ),
                ],
              ),
            ],
            if ((isCustomerPays || isRefundToCustomer) && state.moneyAccounts.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: hasSelectedAccount ? state.selectedMoneyAccountId : null,
                decoration: InputDecoration(
                  labelText: isCustomerPays
                      ? context.tr('الخزينة المستلمة', 'Receiving Account')
                      : context.tr('الخزينة المسحوب منها الرد', 'Refund Account'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                items: state.moneyAccounts.map((acc) {
                  return DropdownMenuItem<String>(
                    value: acc.id,
                    child: Text(
                      context.tr(
                        '${acc.name} (رصيد: ${context.formatMoney(acc.currentBalance)})',
                        '${acc.name} (Balance: ${context.formatMoney(acc.currentBalance)})',
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (accId) => cubit.setPaymentAccount(accId),
              ),
            ],
            if (!netDiff.isZero && !hasSelectedAccount) ...[
              const SizedBox(height: 8),
              Text(
                context.tr(
                  'يرجى اختيار خزينة لتسوية الفارق',
                  'Please select an account to settle the difference',
                ),
                style: TextStyle(color: semantic.danger, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitButton(BuildContext context, ExchangeState state) {
    final hasSettlementAccount =
        state.cart.netDifference.isZero ||
        state.moneyAccounts.any((account) => account.id == state.selectedMoneyAccountId);
    final canSubmit =
        hasSettlementAccount &&
        state.cart.returnedItems.isNotEmpty &&
        state.cart.replacementItems.isNotEmpty &&
        !state.isSubmitting &&
        _merchantId != null &&
        _branchId != null;

    return SizedBox(
      height: 48,
      child: FilledButton.icon(
        icon: state.isSubmitting
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  color: Theme.of(context).colorScheme.onPrimary,
                  strokeWidth: 2,
                ),
              )
            : const Icon(AppIcons.exchange),
        label: Text(
          state.isSubmitting
              ? context.tr('جاري تنفيذ الاستبدال...', 'Processing exchange...')
              : context.tr('إتمام عملية الاستبدال وتحديث المخزون', 'Complete Exchange & Update Stock'),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        onPressed: canSubmit
            ? () {
                context.read<ExchangeCubit>().submitExchange(
                  merchantId: _merchantId!,
                  branchId: _branchId!,
                  requestApproval: _requestApproval,
                  requestCheckoutApproval: (review) => _requestApproval(review, checkout: true),
                );
              }
            : null,
      ),
    );
  }
}

class _ProductSearchSheet extends StatefulWidget {
  final ValueChanged<Product> onProductSelected;

  final String merchantId;
  final String branchId;
  const _ProductSearchSheet({
    required this.onProductSelected,
    required this.merchantId,
    required this.branchId,
  });

  @override
  State<_ProductSearchSheet> createState() => _ProductSearchSheetState();
}

class _ProductSearchSheetState extends State<_ProductSearchSheet> {
  final TextEditingController _searchController = TextEditingController();
  List<Product> _products = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  Future<void> _loadProducts([String? query]) async {
    setState(() => _isLoading = true);
    final repo = getIt<ProductRepository>();
    final list = await repo.getProducts(
      query: query,
      merchantId: widget.merchantId,
      branchId: widget.branchId,
    );
    if (mounted) {
      setState(() {
        _products = list;
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.85,
      padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          SliverToBoxAdapter(
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('اختيار صنف بديل من الكتالوج', 'Select Replacement Item from Catalog'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                      icon: const Icon(AppIcons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: context.tr(
                      'ابحث باسم المنتج أو الباركود...',
                      'Search by product name or barcode...',
                    ),
                    prefixIcon: const Icon(AppIcons.search),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onChanged: (val) => _loadProducts(val),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ],
        body: AppSwitcher(
          child: _isLoading
              ? const LoadingView(items: 6, key: ValueKey('exchange-sheet-loading'))
              : _products.isEmpty
              ? KeyedSubtree(
                  key: const ValueKey('exchange-sheet-empty'),
                  child: EmptyStateView(
                    icon: AppIcons.search,
                    title: context.tr('لا توجد أصناف مطابقة', 'No matching items found'),
                  ),
                )
              : KeyedSubtree(key: const ValueKey('exchange-sheet-list'), child: _buildProductList()),
        ),
      ),
    );
  }

  Widget _buildProductList() {
    final semantic = AppSemanticColors.of(context);
    return ListView.separated(
      itemCount: _products.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final product = _products[index];
        return ListTile(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: semantic.innerTile,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(AppIcons.products, color: semantic.textSecondary, size: 20),
          ),
          title: Text(
            product.name,
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(
                  '${product.barcode ?? ''} • وحدة: ${product.baseUnit.name}',
                  '${product.barcode ?? ''} • Unit: ${product.baseUnit.name}',
                ),
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
              Text(
                context.formatMoney(product.defaultSellingPrice),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.success),
              ),
            ],
          ),
          onTap: () => widget.onProductSelected(product),
        );
      },
    );
  }
}
