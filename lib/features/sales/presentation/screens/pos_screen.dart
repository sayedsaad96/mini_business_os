import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../inventory/presentation/widgets/roll_cut_picker.dart';
import '../../../../app/widgets/line_tax_button.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/camera_scanner_screen.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../commercial/presentation/feature_gate.dart';
import '../widgets/missed_demand_dialog.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../products/domain/models/product.dart';
import '../cubit/pos_cubit.dart';
import '../cubit/pos_state.dart';
import '../dialogs/sale_checkout_dialog.dart';
import '../widgets/pos_mobile_bottom_bar.dart';
import '../widgets/pos_product_card.dart';
import '../widgets/pos_toolbar.dart';

class PosScreen extends StatelessWidget {
  const PosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PosCubit>(
      create: (_) => getIt<PosCubit>()..init(),
      child: const _PosScreenView(),
    );
  }
}

class _PosScreenView extends StatefulWidget {
  const _PosScreenView();

  @override
  State<_PosScreenView> createState() => _PosScreenViewState();
}

class _PosScreenViewState extends State<_PosScreenView> {
  final TextEditingController _barcodeController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _barcodeFocus = FocusNode();
  final FocusNode _searchFocus = FocusNode();
  Timer? _requestFeedback;

  @override
  void dispose() {
    _requestFeedback?.cancel();
    _barcodeController.dispose();
    _searchController.dispose();
    _barcodeFocus.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _focusSearch() {
    if (!mounted) return;
    _searchFocus.requestFocus();
    if (_searchController.text.isNotEmpty) {
      _searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchController.text.length,
      );
    }
  }

  Widget _missedButton(PosState state) => FeatureGate(
    feature: ValueFeature.lostSales,
    capability: AppCapability.createSale,
    builder: (context, scope) => TextButton.icon(
      key: const Key('pos-missed-demand'),
      onPressed: () async {
        final query = _searchController.text.trim();
        final match = query.toLowerCase();
        final candidates = state.filteredProducts.where(
          (p) => match.isNotEmpty &&
              (p.name.toLowerCase() == match ||
                  p.sku?.toLowerCase() == match ||
                  p.barcode == query),
        );
        final saved = await _showSessionDialog<bool>(
          context: context,
          builder: (_) => MissedDemandDialog(
            scope: scope,
            initialName: query,
            product: candidates.singleOrNull,
          ),
        );
        if (saved == true && mounted && context.mounted) {
          // Keep the payment button clear for an immediate checkout.
          _requestFeedback?.cancel();
          setState(() {
            _requestFeedback = Timer(const Duration(seconds: 2), () {
              if (mounted) setState(() => _requestFeedback = null);
            });
          });
        }
      },
      icon: const Icon(AppIcons.add),
      label: Text(_requestFeedback == null
          ? context.tr('طلب غير متوفر', 'Unavailable request')
          : context.tr('تم حفظ الطلب', 'Request saved')),
    ),
  );

  Future<void> _onBarcodeSubmitted(String code) async {
    if (code.trim().isEmpty) return;
    final cubit = context.read<PosCubit>();
    _barcodeController.clear();
    _barcodeFocus.requestFocus();
    try {
      final found = await cubit.scanBarcode(code);
      if (!mounted || found) return;
      showAppSnackBar(
        context,
        context.tr(
          'لم يتم العثور على صنف بالباركود: $code',
          'No item found with barcode: $code',
        ),
        type: AppSnackBarType.warning,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr(
          'تعذر البحث عن الباركود. حاول مرة أخرى.',
          'Unable to look up barcode. Please try again.',
        ),
        type: AppSnackBarType.error,
      );
    }
  }

  Future<void> _onCameraScanPressed() async {
    try {
      final code = await scanWithCamera(context);
      if (!mounted) return;
      _barcodeFocus.requestFocus();
      if (code != null) await _onBarcodeSubmitted(code);
    } catch (_) {
      if (!mounted) return;
      _barcodeFocus.requestFocus();
      showAppSnackBar(
        context,
        context.tr(
          'تعذر تشغيل ماسح الكاميرا. أدخل الباركود يدوياً.',
          'Unable to launch camera scanner. Enter barcode manually.',
        ),
        type: AppSnackBarType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCubit, PosState>(
      listener: (context, state) {
        if (state.errorMessage != null &&
            ModalRoute.of(context)?.isCurrent == true) {
          showAppSnackBar(
            context,
            state.errorMessage!,
            type: AppSnackBarType.error,
          );
        }
      },
      builder: (context, state) {
        final isDesktop = MediaQuery.of(context).size.width >= 800;

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppSemanticColors.of(context).successContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    AppIcons.pointOfSale,
                    size: 18,
                    color: Theme.of(context).colorScheme.secondary,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    context.tr('نقطة البيع السريعة', 'Point of Sale'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: context.tr(
                  'سجل المبيعات والفواتير',
                  'Sales Log & Invoices',
                ),
                icon: const Icon(AppIcons.sales),
                onPressed: () => context.push('/sales'),
              ),
            ],
          ),
          body: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.f2): _focusSearch,
              const SingleActivator(LogicalKeyboardKey.f4): () {
                if (state.cart.isNotEmpty &&
                    ModalRoute.of(context)?.isCurrent == true) {
                  _openCheckoutDialog(context);
                }
              },
            },
            child: Focus(
              autofocus: true,
              child: state.status == PosStatus.loading
                  ? const LoadingView(items: 9, gridStyle: true)
                  : (isDesktop
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 3,
                                child: _buildCatalogPane(
                                  context,
                                  state,
                                  isDesktop: true,
                                ),
                              ),
                              const VerticalDivider(width: 1),
                              Expanded(
                                flex: 2,
                                child: _buildCartPane(context, state),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              Expanded(
                                child: _buildCatalogPane(
                                  context,
                                  state,
                                  isDesktop: false,
                                ),
                              ),
                              PosMobileBottomBar(
                                cart: state.cart,
                                onViewCart: () =>
                                    _showMobileCartModal(context, state),
                                onCheckout: () => _openCheckoutDialog(context),
                              ),
                            ],
                          )),
            ),
          ),
        );
      },
    );
  }

  // ==========================================
  // CATALOG PANE (SEARCH, CATEGORIES, PRODUCTS)
  // ==========================================
  Widget _buildCatalogPane(
    BuildContext context,
    PosState state, {
    required bool isDesktop,
  }) {
    final visibleProducts = state.filteredProducts;
    final scale =
        MediaQuery.textScalerOf(context)
            .scale(14)
            .clamp(14.0, double.infinity) /
        14;
    final filters = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PosToolbar(
          barcodeController: _barcodeController,
          barcodeFocus: _barcodeFocus,
          searchController: _searchController,
          searchFocus: _searchFocus,
          isDesktop: isDesktop,
          onBarcodeSubmitted: _onBarcodeSubmitted,
          onCameraScanPressed: _onCameraScanPressed,
          onSearchChanged: (q) => context.read<PosCubit>().search(q),
        ),
        const SizedBox(height: 12),

        if (visibleProducts.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _missedButton(state),
          ),
        // Category Chips Row
        SizedBox(
          height: 48 * scale,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: FilterChip(
                  label: Text(context.tr('جميع الأصناف', 'All Items')),
                  selected: state.selectedCategoryId == null,
                  onSelected: (_) =>
                      context.read<PosCubit>().selectCategory(null),
                ),
              ),
              ...state.categories.map((cat) {
                final isSelected = state.selectedCategoryId == cat.id;
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: FilterChip(
                    label: Text(cat.name),
                    selected: isSelected,
                    onSelected: (_) =>
                        context.read<PosCubit>().selectCategory(cat.id),
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
    return Padding(
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = ((constraints.maxWidth + 10) / (170 * scale + 10))
              .floor()
              .clamp(1, 12);
          final products = state.loadingProducts && visibleProducts.isEmpty
              ? const LoadingView(items: 9, gridStyle: true)
              : visibleProducts.isEmpty
              ? EmptyStateView(
                  icon: AppIcons.products,
                  title: context.tr(
                    'لا توجد أصناف مطابقة للبحث',
                    'No items match your search',
                  ),
                  hint: context.tr(
                    'جرّب تعديل كلمة البحث أو اختيار صنف آخر',
                    'Try adjusting your search or selecting another category',
                  ),
                  action: CommercialScope.configured
                      ? _missedButton(state)
                      : null,
                )
              : NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification.metrics.extentAfter < 500) {
                      context.read<PosCubit>().loadMoreProducts();
                    }
                    return false;
                  },
                  child: GridView.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent: 92 + 64 * scale,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount:
                        visibleProducts.length +
                        (state.hasMoreProducts ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == visibleProducts.length) {
                        return Center(
                          child: state.loadingProducts
                              ? const CircularProgressIndicator()
                              : TextButton(
                                  onPressed: () => context
                                      .read<PosCubit>()
                                      .loadMoreProducts(),
                                  child: Text(
                                    context.tr('تحميل المزيد', 'Load More'),
                                  ),
                                ),
                        );
                      }
                      final product = visibleProducts[index];
                      return PosProductCard(
                        product: product,
                        onAddToCart: () =>
                            context.read<PosCubit>().addToCart(product),
                        onPickUnits: () =>
                            _showPackagingUnitPicker(context, product),
                      );
                    },
                  ),
                );

          if (isDesktop && constraints.maxHeight >= 420 * scale) {
            return Column(
              children: [
                filters,
                Expanded(child: products),
              ],
            );
          }
          // Let the filters scroll away with the catalog above the keyboard.
          return NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverToBoxAdapter(child: filters),
            ],
            body: products,
          );
        },
      ),
    );
  }

  void _showPackagingUnitPicker(BuildContext context, Product product) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  ctx.tr(
                    'اختر وحدة بيع: ${product.name}',
                    'Select selling unit: ${product.name}',
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  title: Text(
                    '${product.baseUnit.name} (${ctx.tr('أساسي', 'Base')})',
                  ),
                  trailing: Text(ctx.formatMoney(product.defaultSellingPrice)),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.read<PosCubit>().addToCart(product);
                  },
                ),
                const Divider(),
                ...product.packagingUnits.map((pu) {
                  final price =
                      pu.sellingPrice ??
                      product.defaultSellingPrice.multiply(pu.conversionFactor);
                  return ListTile(
                    title: Text(
                      ctx.tr(
                        '${pu.unit.name} (يحتوي على ${pu.conversionFactor} ${product.baseUnit.name})',
                        '${pu.unit.name} (contains ${pu.conversionFactor} ${product.baseUnit.name})',
                      ),
                    ),
                    trailing: Text(ctx.formatMoney(price)),
                    onTap: () {
                      Navigator.pop(ctx);
                      context.read<PosCubit>().addToCart(
                        product,
                        unit: pu.unit,
                        customPrice: price,
                        baseUnitMultiplier: pu.conversionFactor,
                      );
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  // ==========================================
  // CART PANE (TICKET, ITEMS, CHECKOUT BUTTON)
  // ==========================================
  Widget _buildCartPane(BuildContext context, PosState state) {
    final cart = state.cart;
    final semantic = AppSemanticColors.of(context);
    final action = Theme.of(context).colorScheme.secondary;
    final isWalkIn =
        (state.selectedCustomer?.isWalkIn ?? false) ||
        cart.isWalkInCustomer ||
        state.customers.any((c) => c.id == cart.customerId && c.isWalkIn);
    final displayCustomerName = isWalkIn && context.isEnglish
        ? 'Walk-in Customer'
        : cart.customerName;

    return Container(
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        border: BorderDirectional(
          start: BorderSide(color: semantic.gridDivider),
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Customer Picker Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: semantic.innerTile,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: semantic.cardBorder),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final stack = constraints.maxWidth < 310 || textScale > 1.35;
                final changeButton = TextButton(
                  onPressed: () => _showCustomerSelectDialog(context, state),
                  child: Text(context.tr('تغيير العميل', 'Change Customer')),
                );
                final customerRow = Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: semantic.cardBackground,
                      child: Icon(
                        AppIcons.person,
                        color: semantic.textSecondary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayCustomerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: semantic.textPrimary,
                            ),
                          ),
                          if (state.selectedCustomer != null) ...[
                            const SizedBox(height: 2),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    state
                                        .selectedCustomer!
                                        .currentBalance
                                        .isPositive
                                    ? semantic.dangerContainer
                                    : semantic.successContainer,
                                borderRadius: AppRadius.pill,
                              ),
                              child: Text(
                                context.tr(
                                  'الرصيد: ${context.formatMoney(state.selectedCustomer!.currentBalance)}',
                                  'Balance: ${context.formatMoney(state.selectedCustomer!.currentBalance)}',
                                ),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: AppTypography.tabularFigures,
                                  color:
                                      state
                                          .selectedCustomer!
                                          .currentBalance
                                          .isPositive
                                      ? semantic.dangerOnContainer
                                      : semantic.successOnContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!stack) changeButton,
                  ],
                );
                if (!stack) return customerRow;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    customerRow,
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: changeButton,
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),

          // Items List Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    context.tr('الصنف', 'Item'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: semantic.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Center(
                    child: Text(
                      context.tr('الكمية', 'Qty'),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: semantic.textSecondary,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      context.tr('الإجمالي', 'Total'),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: semantic.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 12),

          // Cart Items ListView
          Expanded(
            child: cart.isEmpty
                ? EmptyStateView(
                    icon: AppIcons.cart,
                    title: context.tr('السلة فارغة', 'Cart is empty'),
                    hint: context.tr(
                      'اضغط على أي صنف لإضافته إلى الفاتورة',
                      'Tap any item to add it to the invoice',
                    ),
                  )
                : ListView.separated(
                    itemCount: cart.items.length,
                    separatorBuilder: (_, _) => const Divider(height: 12),
                    itemBuilder: (context, index) {
                      final item = cart.items[index];
                      return Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.product.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: semantic.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${context.formatMoney(item.unitPrice)} / ${item.unit.name}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: semantic.textSecondary,
                                    fontFeatures: AppTypography.tabularFigures,
                                  ),
                                ),
                                RollCutPicker(
                                  productId: item.product.id,
                                  length: item.totalBaseQuantity,
                                  editable: item.baseUnitMultiplier == 1,
                                  selected: item.rollSelection,
                                  reserved: {
                                    for (final other in cart.items)
                                      if (other.id != item.id && other.rollSelection != null)
                                        other.rollSelection!.rollId,
                                  },
                                  onSelect: (choice) => context.read<PosCubit>().selectRoll(item, choice),
                                ),
                                LineTaxButton(
                                  rule: item.taxRule,
                                  onChanged: (rule) => context
                                      .read<PosCubit>()
                                      .setLineTax(item.id, rule),
                                ),
                                if (state.selectedCustomer != null) ...[
                                  Builder(
                                    builder: (ctx) {
                                      final last = state
                                          .lastCustomerPrices['${item.product.id}:${item.unit.id}'];
                                      if (last == null ||
                                          last.unitPrice == item.unitPrice) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: InkWell(
                                          key: Key(
                                            'apply-last-price-${item.product.id}',
                                          ),
                                          borderRadius: AppRadius.pill,
                                          onTap: () => ctx
                                              .read<PosCubit>()
                                              .applyLastCustomerPrice(item.id),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: semantic.infoContainer,
                                              borderRadius: AppRadius.pill,
                                            ),
                                            child: Text(
                                              ctx.tr(
                                                'آخر سعر للعميل: ${ctx.formatMoney(last.unitPrice)} • تطبيق',
                                                'Last price: ${ctx.formatMoney(last.unitPrice)} • Apply',
                                              ),
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: semantic.info,
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 4,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: semantic.innerTile,
                                  borderRadius: AppRadius.pill,
                                  border: Border.all(
                                    color: semantic.cardBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: context.tr(
                                        'إنقاص الكمية',
                                        'Decrease quantity',
                                      ),
                                      icon: Icon(
                                        AppIcons.remove,
                                        size: 18,
                                        color: semantic.textSecondary,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 36,
                                        minHeight: 40,
                                      ),
                                      style: IconButton.styleFrom(
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () {
                                        if (item.quantity.rawValue >
                                            item.quantity.scale) {
                                          context
                                              .read<PosCubit>()
                                              .updateItemQuantity(
                                                item.id,
                                                Quantity(
                                                  item.quantity.rawValue -
                                                      item.quantity.scale,
                                                  scale: item.quantity.scale,
                                                ),
                                              );
                                        } else {
                                          context.read<PosCubit>().removeItem(
                                            item.id,
                                          );
                                        }
                                      },
                                    ),
                                    Flexible(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            item.rollSelection == null
                                                ? item.quantity
                                                      .toDouble()
                                                      .toStringAsFixed(
                                                        item.quantity.scale > 1
                                                            ? 2
                                                            : 0,
                                                      )
                                                : item.quantity
                                                      .toDisplayString(),
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                              fontFeatures:
                                                  AppTypography.tabularFigures,
                                              color: semantic.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: context.tr(
                                        'زيادة الكمية',
                                        'Increase quantity',
                                      ),
                                      icon: Icon(
                                        AppIcons.add,
                                        size: 20,
                                        color: action,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 36,
                                        minHeight: 40,
                                      ),
                                      style: IconButton.styleFrom(
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () {
                                        context
                                            .read<PosCubit>()
                                            .updateItemQuantity(
                                              item.id,
                                              Quantity(
                                                item.quantity.rawValue +
                                                    item.quantity.scale,
                                                scale: item.quantity.scale,
                                              ),
                                            );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 4,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: Text(
                                    context.formatMoney(item.netTotal),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      fontFeatures:
                                          AppTypography.tabularFigures,
                                      color: semantic.textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  tooltip: context.tr(
                                    'حذف الصنف',
                                    'Remove item',
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 40,
                                  ),
                                  style: IconButton.styleFrom(
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () => context
                                      .read<PosCubit>()
                                      .removeItem(item.id),
                                  icon: Icon(
                                    AppIcons.delete,
                                    size: 18,
                                    color: semantic.danger.withValues(
                                      alpha: 0.9,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          const Divider(height: 18),

          // Financial Summary Footer
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('إجمالي الأصناف:', 'Items subtotal:'),
                style: TextStyle(color: semantic.textSecondary, fontSize: 13),
              ),
              Text(
                context.formatMoney(cart.subtotal),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTypography.tabularFigures,
                  color: semantic.textPrimary,
                ),
              ),
            ],
          ),
          if (cart.invoiceDiscount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr('خصم الفاتورة:', 'Invoice discount:'),
                  style: TextStyle(color: semantic.danger, fontSize: 13),
                ),
                Text(
                  '- ${context.formatMoney(cart.invoiceDiscount)}',
                  style: TextStyle(
                    color: semantic.danger,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTypography.tabularFigures,
                  ),
                ),
              ],
            ),
          ],
          if (cart.taxAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr('الضريبة:', 'Tax:'),
                  style: TextStyle(color: semantic.textSecondary, fontSize: 13),
                ),
                Text(
                  context.formatMoney(cart.taxAmount),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTypography.tabularFigures,
                    color: semantic.textPrimary,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: semantic.successContainer,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: semantic.success.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    context.tr('الصافي المطلوب:', 'Net Total:'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: semantic.successOnContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      context.formatMoney(cart.total),
                      maxLines: 1,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 20,
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.successOnContainer,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Action Buttons
          Row(
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                ),
                onPressed: cart.isNotEmpty
                    ? () => context.read<PosCubit>().clearCart()
                    : null,
                child: Icon(
                  AppIcons.delete,
                  color: cart.isNotEmpty ? semantic.danger : semantic.textFaint,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Tooltip(
                  message: context.tr(
                    'فتح شاشة الدفع (F4)',
                    'Open checkout review (F4)',
                  ),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(AppIcons.credit),
                    label: Text(
                      context.tr('دفع وإنهاء الفاتورة', 'Pay & Checkout'),
                    ),
                    onPressed: cart.isNotEmpty
                        ? () => _openCheckoutDialog(context)
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showMobileCartModal(BuildContext context, PosState state) {
    final sessionId = getIt<StaffAuthService>().activeSession?.id;
    if (sessionId == null) return;
    final posCubit = context.read<PosCubit>();
    final textDirection = Directionality.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return _sessionOverlay(
          ctx,
          sessionId,
          () => BlocProvider.value(
            value: posCubit,
            child: Directionality(
              textDirection: textDirection,
              child: BlocBuilder<PosCubit, PosState>(
                builder: (modalCtx, modalState) => SizedBox(
                  height: MediaQuery.of(modalCtx).size.height * 0.75,
                  child: _buildCartPane(modalCtx, modalState),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showCustomerSelectDialog(BuildContext context, PosState state) {
    _showSessionDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(ctx.tr('تحديد العميل', 'Select Customer')),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(AppIcons.store),
                  title: Text(ctx.tr('عميل نقدي عام', 'Walk-in Customer')),
                  onTap: () {
                    context.read<PosCubit>().selectCustomer(null);
                    Navigator.pop(ctx);
                  },
                ),
                const Divider(),
                ...state.customers.map((c) {
                  return ListTile(
                    leading: const Icon(AppIcons.person),
                    title: Text(
                      c.isWalkIn && ctx.isEnglish ? 'Walk-in Customer' : c.name,
                    ),
                    subtitle: Text(
                      ctx.tr(
                        'الرصيد: ${ctx.formatMoney(c.currentBalance)}',
                        'Balance: ${ctx.formatMoney(c.currentBalance)}',
                      ),
                    ),
                    onTap: () {
                      context.read<PosCubit>().selectCustomer(c);
                      Navigator.pop(ctx);
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openCheckoutDialog(BuildContext context) async {
    final cubit = context.read<PosCubit>();
    final result = await _showSessionDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return BlocProvider.value(
          value: cubit,
          child: SaleCheckoutDialog(
            requestApproval: (review) => _showSessionDialog<String>(
              context: ctx,
              barrierDismissible: false,
              builder: (_) => ManagerOverrideDialog.forCheckout(review),
            ),
          ),
        );
      },
    );

    if (result == true && mounted) {
      _showCheckoutSuccessDialog(
        this.context,
        this.context.read<PosCubit>().state,
      );
    }
  }

  void _showCheckoutSuccessDialog(BuildContext context, PosState state) {
    final change = state.lastChangeGiven;
    final saleId = state.lastCheckoutSaleId;

    _showSessionDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final semantic = AppSemanticColors.of(ctx);
        return AlertDialog(
          icon: Icon(AppIcons.success, color: semantic.success, size: 54),
          scrollable: true,
          title: Text(ctx.tr('تم إتمام البيع بنجاح!', 'Sale Completed!')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (change != null && change.isPositive) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.successContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        ctx.tr('الباقي للعميل:', 'Change due:'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: semantic.textPrimary,
                        ),
                      ),
                      Text(
                        ctx.formatMoney(change),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          color: semantic.successOnContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                ctx.tr(
                  'تم حفظ الفاتورة وتحديث رصيد الخزينة والمخزون بنجاح.',
                  'Invoice saved and cash drawer and inventory balances updated.',
                ),
              ),
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: () {
                Navigator.pop(ctx);
                context.read<PosCubit>().resetCheckoutSuccess();
                _barcodeFocus.requestFocus();
              },
              child: Text(ctx.tr('فاتورة جديدة', 'New Sale')),
            ),
            if (saleId != null)
              FilledButton.icon(
                icon: const Icon(AppIcons.print),
                label: Text(
                  ctx.tr('عرض الفاتورة أو الطباعة', 'View / Print Invoice'),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  context.read<PosCubit>().resetCheckoutSuccess();
                  context.push('/sales/$saleId');
                },
              ),
          ],
        );
      },
    );
  }

  Future<T?> _showSessionDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) async {
    final sessionId = getIt<StaffAuthService>().activeSession?.id;
    if (sessionId == null) return null;
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (context) =>
          _sessionOverlay(context, sessionId, () => builder(context)),
    );
  }

  Widget _sessionOverlay(
    BuildContext context,
    String sessionId,
    Widget Function() build,
  ) {
    final route = ModalRoute.of(context);
    final auth = getIt<StaffAuthService>();
    void dismissIfSessionChanged() {
      if (auth.activeSession?.id != sessionId &&
          route != null &&
          route.isActive) {
        route.navigator?.removeRoute(route);
      }
    }

    if (auth.activeSession?.id != sessionId) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => dismissIfSessionChanged(),
      );
      return const SizedBox.shrink();
    }
    return BlocListener<StaffAuthCubit, StaffAuthState>(
      bloc: getIt<StaffAuthCubit>(),
      listener: (_, _) => dismissIfSessionChanged(),
      child: build(),
    );
  }
}
