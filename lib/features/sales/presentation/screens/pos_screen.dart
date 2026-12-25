import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/widgets/line_tax_button.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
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
      showAppSnackBar(
        context,
        'لم يتم العثور على صنف بالباركود: $code',
        type: AppSnackBarType.warning,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, 'تعذر البحث عن الباركود. حاول مرة أخرى.', type: AppSnackBarType.error);
    }
  }

  Future<void> _onCameraScanPressed() async {
    final cubit = context.read<PosCubit>();
    final beforeRaw = cubit.state.cart.items.fold<int>(
      0,
      (sum, item) => sum + item.quantity.rawValue,
    );
    try {
      final result = await cubit.scanCameraBarcode();
      if (!mounted) return;
      if (!result.hasCode) {
        _barcodeFocus.requestFocus();
        showAppSnackBar(
          context,
          result.message ?? 'أدخل الباركود يدوياً',
          type: AppSnackBarType.warning,
        );
        return;
      }
      final afterRaw = cubit.state.cart.items.fold<int>(
        0,
        (sum, item) => sum + item.quantity.rawValue,
      );
      if (afterRaw == beforeRaw) {
        showAppSnackBar(
          context,
          'لم يتم العثور على صنف بالباركود: ${result.code}',
          type: AppSnackBarType.warning,
        );
      }
    } catch (_) {
      if (!mounted) return;
      _barcodeFocus.requestFocus();
      showAppSnackBar(
        context,
        'تعذر تشغيل ماسح الكاميرا. أدخل الباركود يدوياً.',
        type: AppSnackBarType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PosCubit, PosState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
        }
      },
      builder: (context, state) {
        final isDesktop = MediaQuery.of(context).size.width >= 800;

        return Scaffold(
            appBar: AppBar(
            title: Row(
              children: [
                Icon(
                  AppIcons.pointOfSale,
                  size: 20,
                  color: Theme.of(context).colorScheme.secondary,
                ),
                const SizedBox(width: 8),
                const Text('نقطة البيع السريعة (POS)'),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'سجل المبيعات والفواتير',
                icon: const Icon(AppIcons.sales),
                onPressed: () => context.push('/sales'),
              ),
            ],
          ),
          body: state.status == PosStatus.loading
              ? const LoadingView(items: 9, gridStyle: true)
              : LayoutBuilder(
                  builder: (context, constraints) {
                    if (isDesktop) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 3, child: _buildCatalogPane(context, state)),
                          const VerticalDivider(width: 1),
                          Expanded(flex: 2, child: _buildCartPane(context, state)),
                        ],
                      );
                    } else {
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: AnimatedPadding(
                              duration: AppDurations.base,
                              curve: AppCurves.move,
                              padding: EdgeInsets.only(bottom: state.cart.isNotEmpty ? 76 : 0),
                              child: _buildCatalogPane(context, state),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: AnimatedSlide(
                              offset: state.cart.isNotEmpty
                                  ? Offset.zero
                                  : const Offset(0, 1.4),
                              duration: AppDurations.base,
                              curve: AppCurves.move,
                              child: IgnorePointer(
                                ignoring: state.cart.isEmpty,
                                child: _buildMobileBottomBar(context, state),
                              ),
                            ),
                          ),
                        ],
                      );
                    }
                  },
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
                    prefixIcon: Icon(AppIcons.scan, size: 20),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  onSubmitted: _onBarcodeSubmitted,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                key: const Key('pos-camera-scan-button'),
                tooltip: 'مسح بالكاميرا',
                icon: const Icon(AppIcons.qrCode),
                onPressed: _onCameraScanPressed,
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    hintText: 'بحث باسم الصنف أو الكود...',
                    prefixIcon: Icon(AppIcons.search, size: 20),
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
                ? const LoadingView(items: 9, gridStyle: true)
                : visibleProducts.isEmpty
                ? const EmptyStateView(
                    icon: AppIcons.products,
                    title: 'لا توجد أصناف مطابقة للبحث',
                    hint: 'جرّب تعديل كلمة البحث أو اختيار صنف آخر',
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
    final semantic = AppSemanticColors.of(context);
    final action = Theme.of(context).colorScheme.secondary;
    final info = semantic.info;

    return Card(
      clipBehavior: Clip.antiAlias,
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
                      color: semantic.successContainer,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      product.baseUnit.name,
                      style: TextStyle(
                          fontSize: 10, color: semantic.success, fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (product.packagingUnits.isNotEmpty)
                    InkWell(
                      onTap: () => _showPackagingUnitPicker(context, product),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: semantic.infoContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '+ وحدات أخرى',
                          style: TextStyle(fontSize: 10, color: info, fontWeight: FontWeight.bold),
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
                  style: TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13, color: semantic.textPrimary),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      product.defaultSellingPrice.formatArabic(),
                      style: TextStyle(
                        color: action,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(AppIcons.add, color: action, size: 22),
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
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'اختر وحدة بيع: ${product.name}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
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
    final semantic = AppSemanticColors.of(context);
    final action = Theme.of(context).colorScheme.secondary;

    return Container(
      color: semantic.cardBackground,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Customer Picker Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: semantic.innerTile,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: semantic.cardBorder),
            ),
            child: Row(
              children: [
                Icon(AppIcons.person, color: semantic.textSecondary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cart.customerName,
                        style: TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 14, color: semantic.textPrimary),
                      ),
                      if (state.selectedCustomer != null)
                        Text(
                          'الرصيد: ${state.selectedCustomer!.currentBalance.formatArabic()}',
                          style: TextStyle(
                            fontSize: 11,
                            color: state.selectedCustomer!.currentBalance.isPositive
                                ? semantic.danger
                                : semantic.success,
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                Expanded(flex: 4, child: Text('الصنف', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: semantic.textSecondary))),
                Expanded(flex: 3, child: Center(child: Text('الكمية', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: semantic.textSecondary)))),
                Expanded(flex: 3, child: Align(alignment: AlignmentDirectional.centerEnd, child: Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: semantic.textSecondary)))),
              ],
            ),
          ),
          const Divider(height: 10),

          // Cart Items ListView
          Expanded(
            child: cart.isEmpty
                ? const EmptyStateView(
                    icon: AppIcons.cart,
                    title: 'السلة فارغة',
                    hint: 'اضغط على أي صنف لإضافته إلى الفاتورة',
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
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: semantic.textPrimary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${item.unitPrice.formatArabic()} / ${item.unit.name}',
                                  style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                                ),
                                LineTaxButton(
                                  rule: item.taxRule,
                                  onChanged: (rule) => context.read<PosCubit>().setLineTax(item.id, rule),
                                ),
                                if (state.selectedCustomer != null) ...[
                                  Builder(
                                    builder: (ctx) {
                                      final last = state.lastCustomerPrices[
                                          '${item.product.id}:${item.unit.id}'];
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
                                          borderRadius: BorderRadius.circular(6),
                                          onTap: () => ctx
                                              .read<PosCubit>()
                                              .applyLastCustomerPrice(item.id),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: semantic.infoContainer,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              'آخر سعر للعميل: ${last.unitPrice.formatArabic()} • تطبيق',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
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
                            flex: 3,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: Icon(AppIcons.remove, size: 20, color: semantic.textSecondary),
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
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: semantic.textPrimary),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  icon: Icon(AppIcons.add, size: 20, color: action),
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
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                        color: semantic.textPrimary),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => context.read<PosCubit>().removeItem(item.id),
                                  borderRadius: BorderRadius.circular(AppRadius.sm),
                                  child: Icon(AppIcons.delete, size: 18, color: semantic.danger),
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
              Text('إجمالي الأصناف:', style: TextStyle(color: semantic.textSecondary, fontSize: 13)),
              Text(cart.subtotal.formatArabic(), style: TextStyle(fontSize: 13, color: semantic.textPrimary)),
            ],
          ),
          if (cart.invoiceDiscount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('خصم الفاتورة:', style: TextStyle(color: semantic.danger, fontSize: 13)),
                Text('- ${cart.invoiceDiscount.formatArabic()}', style: TextStyle(color: semantic.danger, fontSize: 13)),
              ],
            ),
          ],
          if (cart.taxAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('الضريبة:', style: TextStyle(color: semantic.textSecondary, fontSize: 13)),
                Text(cart.taxAmount.formatArabic(), style: TextStyle(fontSize: 13, color: semantic.textPrimary)),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: semantic.successContainer,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('الصافي المطلوب:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: semantic.successOnContainer)),
                Text(
                  cart.total.formatArabic(),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: semantic.successOnContainer),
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
                child: Icon(AppIcons.delete, color: semantic.danger),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(AppIcons.credit),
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
    final semantic = AppSemanticColors.of(context);
    final action = Theme.of(context).colorScheme.secondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        border: Border(top: BorderSide(color: semantic.cardBorder)),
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
              icon: Icon(AppIcons.cart, color: semantic.textPrimary),
              onPressed: () => _showMobileCartModal(context, state),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('المطلوب:', style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
                Text(
                  state.cart.total.formatArabic(),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: action),
                ),
              ],
            ),
          ),
          FilledButton(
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
        return AlertDialog(
          title: const Text('تحديد العميل'),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(AppIcons.store),
                  title: const Text('عميل نقدي عام'),
                  onTap: () {
                    context.read<PosCubit>().selectCustomer(null);
                    Navigator.pop(ctx);
                  },
                ),
                const Divider(),
                ...state.customers.map((c) {
                  return ListTile(
                    leading: const Icon(AppIcons.person),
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
        final semantic = AppSemanticColors.of(ctx);
        return AlertDialog(
          icon: Icon(AppIcons.success, color: semantic.success, size: 54),
          title: const Text('تم إتمام البيع بنجاح!'),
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
                      Text('الباقي للعميل:', style: TextStyle(fontWeight: FontWeight.w700, color: semantic.textPrimary)),
                      Text(change.formatArabic(), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: semantic.successOnContainer)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text('تم حفظ الفاتورة وتحديث رصيد الخزينة والمخزون بنجاح.'),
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
              FilledButton.icon(
                icon: const Icon(AppIcons.print),
                label: const Text('عرض الفاتورة / طباعة'),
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
