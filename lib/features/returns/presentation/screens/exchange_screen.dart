import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity.dart';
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
      final result = await showDialog<String>(context: context, barrierDismissible: false, builder: (dialogContext) {
        final route = ModalRoute.of(dialogContext);
        _approvalRoute = route;
        void dismiss() {
          if (auth.activeSession?.id != sessionId && route != null && route.isActive) route.navigator?.removeRoute(route);
        }
        if (auth.activeSession?.id != sessionId) {
          WidgetsBinding.instance.addPostFrameCallback((_) => dismiss());
          return const SizedBox.shrink();
        }
        return BlocListener<StaffAuthCubit, StaffAuthState>(
          bloc: getIt<StaffAuthCubit>(), listener: (_, _) => dismiss(),
          child: checkout ? ManagerOverrideDialog.forCheckout(review as CheckoutApprovalRequired) : ManagerOverrideDialog.forReturn(review),
        );
      });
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
    await cubit.loadPrerequisites(
      merchantId: merchantId,
      branchId: branchId,
      sourceSaleId: widget.saleId,
    );
  }

  void _showAddProductSheet(BuildContext context) {
    if (_merchantId == null || _branchId == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.errorMessage!),
              backgroundColor: AppTheme.roseDanger,
            ),
          );
        }
        if (state.isSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم إتمام عملية الاستبدال وتحديث المخزون بنجاح'),
              backgroundColor: AppTheme.emeraldAction,
            ),
          );
          context.pop(true);
        }
      },
      builder: (context, state) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              title: const Text(
                'عملية استبدال أصناف (Exchange)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            body: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildPartyHeader(state),
                            const SizedBox(height: 16),
                            _buildReturnedSection(context, state),
                            const SizedBox(height: 16),
                            _buildReplacementSection(context, state),
                            const SizedBox(height: 16),
                            _buildFinancialDeltaCard(context, state),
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
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFEFF6FF),
              child: Icon(Icons.swap_horiz_rounded, color: Color(0xFF2563EB)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('استبدال صنف بآخر مع تسوية الفارق المالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  Text(
                    'العميل: ${state.customerName ?? 'عميل نقدي'}',
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReturnedSection(BuildContext context, ExchangeState state) {
    final cubit = context.read<ExchangeCubit>();
    final returnedItems = state.cart.returnedItems;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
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
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.arrow_circle_down_rounded, color: AppTheme.roseDanger, size: 20),
                    SizedBox(width: 6),
                    Text(
                      '١. الأصناف المرتجعة المستلمة',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ],
                ),
                Text(
                  'الإجمالي: ${state.cart.returnTotal.formatted}',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.roseDanger, fontSize: 14),
                ),
                if (state.cart.returnTax.isPositive)
                  Text('تشمل ضريبة ${state.cart.returnTax.formatted}'),
              ],
            ),
            const Divider(height: 20),
            if (returnedItems.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: Text('لا توجد أصناف مرتجعة محددة', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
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

                  return Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.productName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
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
                                '${item.quantity.toDisplayString()} ${item.unitName} × ${item.unitPrice.formatted}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                              ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                ChoiceChip(
                                  label: const Text('صالح للبيع', style: TextStyle(fontSize: 10)),
                                  selected: !isDamaged,
                                  selectedColor: AppTheme.emeraldLight,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) {
                                    cubit.toggleReturnedItemCondition(index, ReturnCondition.resaleable);
                                  },
                                ),
                                ChoiceChip(
                                  label: const Text('تالف / هالك', style: TextStyle(fontSize: 10)),
                                  selected: isDamaged,
                                  selectedColor: AppTheme.roseLight,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) {
                                    cubit.toggleReturnedItemCondition(index, ReturnCondition.damaged);
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Text(
                        item.totalAmount.formatted,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: AppTheme.roseDanger, size: 20),
                        onPressed: () => cubit.removeReturnedItem(index),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplacementSection(BuildContext context, ExchangeState state) {
    final cubit = context.read<ExchangeCubit>();
    final replacementItems = state.cart.replacementItems;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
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
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.arrow_circle_up_rounded, color: AppTheme.emeraldAction, size: 20),
                    SizedBox(width: 6),
                    Text(
                      '٢. الأصناف البديلة الجديدة',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ],
                ),
                Text(
                  'الإجمالي: ${state.cart.replacementTotal.formatted}',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.emeraldAction, fontSize: 14),
                ),
              ],
            ),
            const Divider(height: 20),
            if (replacementItems.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: Text('يرجى اختيار صنف بديل من الكتالوج', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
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

                  return Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.productName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            Text(
                              'سعر البيع: ${item.unitPrice.formatted} • ${item.unitName}',
                              style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                            ),
                          ],
                        ),
                      ),
                      // Qty controls
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove, size: 14),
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
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                item.quantity.toDisplayString(),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add, size: 14),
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
                      const SizedBox(width: 12),
                      Text(
                        item.totalPrice.formatted,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.emeraldAction),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: AppTheme.roseDanger, size: 20),
                        onPressed: () => cubit.removeReplacementItem(index),
                      ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('إضافة صنف بديل من الكتالوج'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.slatePrimary,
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
    final cubit = context.read<ExchangeCubit>();
    final netDiff = state.cart.netDifference; // replacementTotal - returnTotal
    final isCustomerPays = netDiff.minorUnits > 0;
    final isRefundToCustomer = netDiff.minorUnits < 0;
    final hasSelectedAccount = state.moneyAccounts.any((account) => account.id == state.selectedMoneyAccountId);

    Color cardBg = const Color(0xFFF8FAFC);
    Color borderColor = const Color(0xFFCBD5E1);
    String titleText = 'استبدال متكافئ (بدون فارق نقدي)';
    String valueText = '0.00 ج.م';
    Color valueColor = AppTheme.slatePrimary;

    if (isCustomerPays) {
      cardBg = const Color(0xFFF0FDF4);
      borderColor = const Color(0xFF86EFAC);
      titleText = 'مبلغ مطلوب تحصيله من العميل (فارق)';
      valueText = '+${netDiff.formatted}';
      valueColor = AppTheme.emeraldAction;
    } else if (isRefundToCustomer) {
      cardBg = const Color(0xFFFFFBEB);
      borderColor = const Color(0xFFFDE68A);
      titleText = 'مبلغ مسترد للعميل من المحل (فارق)';
      valueText = '-${netDiff.abs().formatted}';
      valueColor = AppTheme.amberWarning;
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
                    const Text('٣. صافي الفارق المالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(titleText, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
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
                'مبلغ مسدد من مديونية الفاتورة الأصلية: ${state.cart.sourceDebtApplied.formatted}',
                style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
              ),
            ],
            if (isCustomerPays) ...[
              const Divider(height: 20),
              const Text('طريقة دفع الفارق:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('نقداً'),
                    selected: state.paymentMethod == PaymentMethod.cash,
                    onSelected: (_) => cubit.setPaymentMethod(PaymentMethod.cash),
                  ),
                  ChoiceChip(
                    label: const Text('بطاقة بنكية'),
                    selected: state.paymentMethod == PaymentMethod.card,
                    onSelected: (_) => cubit.setPaymentMethod(PaymentMethod.card),
                  ),
                  ChoiceChip(
                    label: const Text('إنستاباي (InstaPay)'),
                    selected: state.paymentMethod == PaymentMethod.instapay,
                    onSelected: (_) => cubit.setPaymentMethod(PaymentMethod.instapay),
                  ),
                ],
              ),
            ],
            if ((isCustomerPays || isRefundToCustomer) && state.moneyAccounts.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: hasSelectedAccount ? state.selectedMoneyAccountId : null,
                decoration: InputDecoration(
                  labelText: isCustomerPays ? 'الخزينة المستلمة' : 'الخزينة المسحوب منها الرد',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                items: state.moneyAccounts.map((acc) {
                  return DropdownMenuItem<String>(
                    value: acc.id,
                    child: Text('${acc.name} (رصيد: ${acc.currentBalance.formatted})'),
                  );
                }).toList(),
                onChanged: (accId) => cubit.setPaymentAccount(accId),
              ),
            ],
            if (!netDiff.isZero && !hasSelectedAccount) ...[
              const SizedBox(height: 8),
              const Text('يرجى اختيار خزينة لتسوية الفارق', style: TextStyle(color: AppTheme.roseDanger, fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitButton(BuildContext context, ExchangeState state) {
    final hasSettlementAccount = state.cart.netDifference.isZero ||
        state.moneyAccounts.any((account) => account.id == state.selectedMoneyAccountId);
    final canSubmit = hasSettlementAccount &&
        state.cart.returnedItems.isNotEmpty &&
        state.cart.replacementItems.isNotEmpty &&
        !state.isSubmitting &&
        _merchantId != null &&
        _branchId != null;

    return SizedBox(
      height: 48,
      child: ElevatedButton.icon(
        icon: state.isSubmitting
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              )
            : const Icon(Icons.sync_alt_rounded),
        label: Text(
          state.isSubmitting ? 'جاري تنفيذ الاستبدال...' : 'إتمام عملية الاستبدال وتحديث المخزون',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.emeraldAction,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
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
  const _ProductSearchSheet({required this.onProductSelected, required this.merchantId, required this.branchId});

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
    final list = await repo.getProducts(query: query, merchantId: widget.merchantId, branchId: widget.branchId);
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.75,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('اختيار صنف بديل من الكتالوج', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'ابحث باسم المنتج أو الباركود...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onChanged: (val) => _loadProducts(val),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _products.isEmpty
                      ? const Center(child: Text('لا توجد أصناف مطابقة'))
                      : ListView.separated(
                          itemCount: _products.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final product = _products[index];
                            return ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFFF1F5F9),
                                child: Icon(Icons.inventory_2_outlined, color: AppTheme.slatePrimary, size: 20),
                              ),
                              title: Text(product.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              subtitle: Text(
                                '${product.barcode ?? ''} • وحدة: ${product.baseUnit.name}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                              ),
                              trailing: Text(
                                product.defaultSellingPrice.formatted,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: AppTheme.emeraldAction,
                                ),
                              ),
                              onTap: () => widget.onProductSelected(product),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
