import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/widgets/line_tax_button.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../products/domain/models/product.dart';
import '../cubit/pos_cubit.dart';
import '../cubit/pos_state.dart';
import '../dialogs/sale_checkout_dialog.dart';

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

  @override
  void dispose() {
    _barcodeController.dispose();
    _searchController.dispose();
    _barcodeFocus.dispose();
    super.dispose();
  }

  Future<void> _onBarcodeSubmitted(String code) async {
    if (code.trim().isEmpty) return;
    final cubit = context.read<PosCubit>();
    _barcodeController.clear();
    _barcodeFocus.requestFocus();
    try {
      final found = await cubit.scanBarcode(code);
      if (!mounted || found) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('لم يتم العثور على صنف بالباركود: $code'),
          backgroundColor: AppTheme.amberWarning,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر البحث عن الباركود. حاول مرة أخرى.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCubit, PosState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.errorMessage!), backgroundColor: AppTheme.roseDanger),
          );
        }
      },
      builder: (context, state) {
        final isDesktop = MediaQuery.of(context).size.width >= 800;

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              title: const Row(
                children: [
                  Icon(Icons.point_of_sale_rounded, color: Colors.white),
                  SizedBox(width: 8),
                  Text('نقطة البيع السريعة (POS)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'سجل المبيعات والفواتير',
                  icon: const Icon(Icons.receipt_long_rounded),
                  onPressed: () => context.push('/sales'),
                ),
              ],
            ),
            body: state.status == PosStatus.loading
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(
                    builder: (context, constraints) {
                      if (isDesktop) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 3, child: _buildCatalogPane(context, state)),
                            const VerticalDivider(width: 1, color: Color(0xFFCBD5E1)),
                            Expanded(flex: 2, child: _buildCartPane(context, state)),
                          ],
                        );
                      } else {
                        return Stack(
                          children: [
                            Positioned.fill(
                              bottom: state.cart.isNotEmpty ? 76 : 0,
                              child: _buildCatalogPane(context, state),
                            ),
                            if (state.cart.isNotEmpty)
                              Positioned(
                                bottom: 0,
                                left: 0,
                                right: 0,
                                child: _buildMobileBottomBar(context, state),
                              ),
                          ],
                        );
                      }
                    },
                  ),
          ),
        );
      },
    );
  }

  // ==========================================
  // CATALOG PANE (SEARCH, CATEGORIES, PRODUCTS)
  // ==========================================
  Widget _buildCatalogPane(BuildContext context, PosState state) {
    final visibleProducts = state.filteredProducts;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Barcode Scanner & Search row
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _barcodeController,
                  focusNode: _barcodeFocus,
                  decoration: const InputDecoration(
                    hintText: 'مسح الباركود (Enter)...',
                    prefixIcon: Icon(Icons.qr_code_scanner, color: AppTheme.emeraldAction),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  onSubmitted: _onBarcodeSubmitted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    hintText: 'بحث باسم الصنف أو الكود...',
                    prefixIcon: Icon(Icons.search, color: AppTheme.slateSecondary),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  onChanged: (q) => context.read<PosCubit>().search(q),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Category Chips Row
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: FilterChip(
                    label: const Text('جميع الأصناف'),
                    selected: state.selectedCategoryId == null,
                    onSelected: (_) => context.read<PosCubit>().selectCategory(null),
                  ),
                ),
                ...state.categories.map((cat) {
                  final isSelected = state.selectedCategoryId == cat.id;
                  return Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: FilterChip(
                      label: Text(cat.name),
                      selected: isSelected,
                      onSelected: (_) => context.read<PosCubit>().selectCategory(cat.id),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Products Grid
          Expanded(
            child: state.loadingProducts && visibleProducts.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : visibleProducts.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.inventory_2_outlined, size: 48, color: AppTheme.slateSecondary),
                        SizedBox(height: 8),
                        Text('لا توجد أصناف مطابقة للبحث', style: TextStyle(color: AppTheme.slateSecondary)),
                      ],
                    ),
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.metrics.extentAfter < 500) {
                        context.read<PosCubit>().loadMoreProducts();
                      }
                      return false;
                    },
                    child: GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      childAspectRatio: 1.15,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: visibleProducts.length + (state.hasMoreProducts ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == visibleProducts.length) {
                        return Center(child: state.loadingProducts
                            ? const CircularProgressIndicator()
                            : TextButton(onPressed: () => context.read<PosCubit>().loadMoreProducts(), child: const Text('تحميل المزيد')));
                      }
                      final product = visibleProducts[index];
                      return _buildProductCard(context, product);
                    },
                  )),
          ),
        ],
      ),
    );
  }

  Widget _buildProductCard(BuildContext context, Product product) {
    return Card(
      elevation: 1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: InkWell(
        onTap: () => context.read<PosCubit>().addToCart(product),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.emeraldLight,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      product.baseUnit.name,
                      style: const TextStyle(fontSize: 10, color: AppTheme.emeraldAction, fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (product.packagingUnits.isNotEmpty)
                    InkWell(
                      onTap: () => _showPackagingUnitPicker(context, product),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '+ وحدات أخرى',
                          style: TextStyle(fontSize: 10, color: Color(0xFF0284C7), fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      product.defaultSellingPrice.formatArabic(),
                      style: const TextStyle(
                        color: AppTheme.emeraldAction,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.add_circle, color: AppTheme.emeraldAction, size: 22),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPackagingUnitPicker(BuildContext context, Product product) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'اختر وحدة بيع: ${product.name}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 12),
                ListTile(
                  title: Text('${product.baseUnit.name} (أساسي)'),
                  trailing: Text(product.defaultSellingPrice.formatArabic()),
                  onTap: () {
                    Navigator.pop(ctx);
                    context.read<PosCubit>().addToCart(product);
                  },
                ),
                const Divider(),
                ...product.packagingUnits.map((pu) {
                  final price = pu.sellingPrice ?? product.defaultSellingPrice.multiply(pu.conversionFactor);
                  return ListTile(
                    title: Text('${pu.unit.name} (يحتوي على ${pu.conversionFactor} ${product.baseUnit.name})'),
                    trailing: Text(price.formatArabic()),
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

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Customer Picker Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.surfaceLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Icon(Icons.person_pin_circle_rounded, color: AppTheme.slateSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cart.customerName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      if (state.selectedCustomer != null)
                        Text(
                          'الرصيد: ${state.selectedCustomer!.currentBalance.formatArabic()}',
                          style: TextStyle(
                            fontSize: 11,
                            color: state.selectedCustomer!.currentBalance.isPositive ? AppTheme.roseDanger : AppTheme.emeraldAction,
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _showCustomerSelectDialog(context, state),
                  child: const Text('تغيير العميل'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Items List Header
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                Expanded(flex: 4, child: Text('الصنف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.slateSecondary))),
                Expanded(flex: 3, child: Center(child: Text('الكمية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.slateSecondary)))),
                Expanded(flex: 3, child: Align(alignment: Alignment.centerLeft, child: Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.slateSecondary)))),
              ],
            ),
          ),
          const Divider(height: 10),

          // Cart Items ListView
          Expanded(
            child: cart.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.remove_shopping_cart_outlined, size: 40, color: AppTheme.slateSecondary),
                        SizedBox(height: 8),
                        Text('السلة فارغة - اضغط على صنف للإضافة', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: cart.items.length,
                    separatorBuilder: (_, _) => const Divider(height: 8),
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
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${item.unitPrice.formatArabic()} / ${item.unit.name}',
                                  style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                                ),
                                LineTaxButton(
                                  rule: item.taxRule,
                                  onChanged: (rule) => context.read<PosCubit>().setLineTax(item.id, rule),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () {
                                    if (item.quantity.rawValue > item.quantity.scale) {
                                      context.read<PosCubit>().updateItemQuantity(
                                            item.id,
                                            Quantity(item.quantity.rawValue - item.quantity.scale, scale: item.quantity.scale),
                                          );
                                    } else {
                                      context.read<PosCubit>().removeItem(item.id);
                                    }
                                  },
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  item.quantity.toDouble().toStringAsFixed(item.quantity.scale > 1 ? 2 : 0),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline, size: 20, color: AppTheme.emeraldAction),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () {
                                    context.read<PosCubit>().updateItemQuantity(
                                          item.id,
                                          Quantity(item.quantity.rawValue + item.quantity.scale, scale: item.quantity.scale),
                                        );
                                  },
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: Text(
                                    item.netTotal.formatArabic(),
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => context.read<PosCubit>().removeItem(item.id),
                                  child: const Icon(Icons.delete_outline, size: 18, color: AppTheme.roseDanger),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          const Divider(height: 16),

          // Financial Summary Footer
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('إجمالي الأصناف:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
              Text(cart.subtotal.formatArabic(), style: const TextStyle(fontSize: 13)),
            ],
          ),
          if (cart.invoiceDiscount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('خصم الفاتورة:', style: TextStyle(color: AppTheme.roseDanger, fontSize: 13)),
                Text('- ${cart.invoiceDiscount.formatArabic()}', style: const TextStyle(color: AppTheme.roseDanger, fontSize: 13)),
              ],
            ),
          ],
          if (cart.taxAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('الضريبة:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                Text(cart.taxAmount.formatArabic(), style: const TextStyle(fontSize: 13)),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.emeraldLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('الصافي المطلوب:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.emeraldAction)),
                Text(
                  cart.total.formatArabic(),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: AppTheme.emeraldAction),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Action Buttons
          Row(
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
                onPressed: cart.isNotEmpty ? () => context.read<PosCubit>().clearCart() : null,
                child: const Icon(Icons.delete_sweep_outlined, color: AppTheme.roseDanger),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.payments_rounded),
                  label: const Text('دفع وإنهاء الفاتورة'),
                  onPressed: cart.isNotEmpty ? () => _openCheckoutDialog(context) : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // MOBILE BOTTOM BAR
  // ==========================================
  Widget _buildMobileBottomBar(BuildContext context, PosState state) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          Badge(
            label: Text('${state.cart.itemCount}'),
            child: IconButton(
              icon: const Icon(Icons.shopping_cart_rounded, color: AppTheme.slatePrimary),
              onPressed: () => _showMobileCartModal(context, state),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('المطلوب:', style: TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
                Text(
                  state.cart.total.formatArabic(),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.emeraldAction),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () => _openCheckoutDialog(context),
            child: const Text('دفع'),
          ),
        ],
      ),
    );
  }

  void _showMobileCartModal(BuildContext context, PosState state) {
    final sessionId = getIt<StaffAuthService>().activeSession?.id;
    if (sessionId == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return _sessionOverlay(ctx, sessionId, () => BlocProvider.value(
            value: context.read<PosCubit>(),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.75,
                child: _buildCartPane(context, state),
              ),
            ),
          ));
      },
    );
  }

  void _showCustomerSelectDialog(BuildContext context, PosState state) {
    _showSessionDialog<void>(
      context: context,
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تحديد العميل'),
            content: SizedBox(
              width: 360,
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: const Icon(Icons.storefront),
                    title: const Text('عميل نقدي عام'),
                    onTap: () {
                      context.read<PosCubit>().selectCustomer(null);
                      Navigator.pop(ctx);
                    },
                  ),
                  const Divider(),
                  ...state.customers.map((c) {
                    return ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(c.name),
                      subtitle: Text('الرصيد: ${c.currentBalance.formatArabic()}'),
                      onTap: () {
                        context.read<PosCubit>().selectCustomer(c);
                        Navigator.pop(ctx);
                      },
                    );
                  }),
                ],
              ),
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
          child: SaleCheckoutDialog(requestApproval: (review) => _showSessionDialog<String>(
            context: ctx, barrierDismissible: false,
            builder: (_) => ManagerOverrideDialog.forCheckout(review),
          )),
        );
      },
    );

    if (result == true && mounted) {
      _showCheckoutSuccessDialog(this.context, this.context.read<PosCubit>().state);
    }
  }

  void _showCheckoutSuccessDialog(BuildContext context, PosState state) {
    final change = state.lastChangeGiven;
    final saleId = state.lastCheckoutSaleId;

    _showSessionDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            icon: const Icon(Icons.check_circle, color: AppTheme.emeraldAction, size: 54),
            title: const Text('تم إتمام البيع بنجاح!'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (change != null && change.isPositive) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.emeraldLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('الباقي للعميل:', style: TextStyle(fontWeight: FontWeight.bold)),
                        Text(change.formatArabic(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppTheme.emeraldAction)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const Text('تم حفظ الفاتورة وتحديث رصيد الخزينة والمخزون بنجاح.'),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  context.read<PosCubit>().resetCheckoutSuccess();
                },
                child: const Text('فاتورة جديدة'),
              ),
              if (saleId != null)
                ElevatedButton.icon(
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('عرض الفاتورة / طباعة'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    context.read<PosCubit>().resetCheckoutSuccess();
                    context.push('/sales/$saleId');
                  },
                ),
            ],
          ),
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
      builder: (context) => _sessionOverlay(context, sessionId, () => builder(context)),
    );
  }

  Widget _sessionOverlay(BuildContext context, String sessionId, Widget Function() build) {
    final route = ModalRoute.of(context);
    final auth = getIt<StaffAuthService>();
    void dismissIfSessionChanged() {
      if (auth.activeSession?.id != sessionId && route != null && route.isActive) {
        route.navigator?.removeRoute(route);
      }
    }

    if (auth.activeSession?.id != sessionId) {
      WidgetsBinding.instance.addPostFrameCallback((_) => dismissIfSessionChanged());
      return const SizedBox.shrink();
    }
    return BlocListener<StaffAuthCubit, StaffAuthState>(
      bloc: getIt<StaffAuthCubit>(),
      listener: (_, _) => dismissIfSessionChanged(),
      child: build(),
    );
  }
}
