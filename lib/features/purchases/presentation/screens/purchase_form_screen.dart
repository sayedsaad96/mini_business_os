import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../../app/widgets/line_tax_button.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/models/supplier.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/product_packaging_unit.dart';
import '../../../products/domain/models/unit.dart';
import '../../domain/models/purchase_invoice.dart';
import '../../domain/models/purchase_prefill.dart';
import '../cubit/purchase_form_cubit.dart';
import '../cubit/purchase_form_state.dart';

class PurchaseFormScreen extends StatelessWidget {
  const PurchaseFormScreen({super.key, this.prefill});

  final PurchasePrefillRequest? prefill;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PurchaseFormCubit>(
      create: (_) => getIt<PurchaseFormCubit>()..init(prefill: prefill),
      child: _PurchaseFormScreenView(prefill: prefill),
    );
  }
}

class _PurchaseFormScreenView extends StatefulWidget {
  const _PurchaseFormScreenView({this.prefill});

  final PurchasePrefillRequest? prefill;

  @override
  State<_PurchaseFormScreenView> createState() => _PurchaseFormScreenViewState();
}

class _PurchaseFormScreenViewState extends State<_PurchaseFormScreenView> {
  final TextEditingController _supplierInvoiceController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _taxController = TextEditingController();
  final TextEditingController _splitPaidController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initialNotes = widget.prefill?.notes?.trim();
    if (initialNotes != null && initialNotes.isNotEmpty) {
      _notesController.text = initialNotes;
    }
  }

  @override
  void dispose() {
    _supplierInvoiceController.dispose();
    _notesController.dispose();
    _discountController.dispose();
    _taxController.dispose();
    _splitPaidController.dispose();
    super.dispose();
  }

  void _showAddItemDialog(BuildContext context, List<Product> products) {
    final cubit = context.read<PurchaseFormCubit>();
    Product? selectedProduct = products.isNotEmpty ? products.first : null;
    Unit? selectedUnit = selectedProduct?.baseUnit;
    int baseUnitMultiplier = 1;
    final qtyController = TextEditingController(text: '1');
    final costController = TextEditingController(
      text: selectedProduct != null ? (selectedProduct.purchaseCost.minorUnits / 100).toStringAsFixed(2) : '0.00',
    );
    final discountController = TextEditingController(text: '0');
    String? inputError;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final semantic = AppSemanticColors.of(context);
            final currencySymbol = (selectedProduct?.purchaseCost.currency ?? cubit.state.currency)
                .localizedSymbol(context.isEnglish);
            return AlertDialog(
              scrollable: true,
              title: Text(
                context.tr('إضافة صنف للفاتورة', 'Add Item to Invoice'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Product selector
                    DropdownButtonFormField<Product>(
                      initialValue: selectedProduct,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr('الصنف أو المنتج', 'Product / Item'),
                        isDense: true,
                      ),
                      items: products.map((p) {
                        return DropdownMenuItem(
                          value: p,
                          child: Text(p.name, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (p) {
                        if (p != null) {
                          setDialogState(() {
                            selectedProduct = p;
                            selectedUnit = p.baseUnit;
                            baseUnitMultiplier = 1;
                            costController.text = (p.purchaseCost.minorUnits / 100).toStringAsFixed(2);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),

                    // Packaging Unit selector
                    if (selectedProduct != null)
                      DropdownButtonFormField<dynamic>(
                        initialValue: selectedUnit,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.tr('وحدة الشراء', 'Purchase Unit'),
                          isDense: true,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: selectedProduct!.baseUnit,
                            child: Text(
                              '${selectedProduct!.baseUnit.name} (${context.tr('أساسية', 'Base')})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ...selectedProduct!.packagingUnits.map((pkg) {
                            return DropdownMenuItem(
                              value: pkg,
                              child: Text(
                                '${pkg.unit.name} (${pkg.conversionFactor} ${selectedProduct!.baseUnit.name})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() {
                              if (val is Unit) {
                                selectedUnit = val;
                                baseUnitMultiplier = 1;
                                costController.text = (selectedProduct!.purchaseCost.minorUnits / 100)
                                    .toStringAsFixed(2);
                              } else if (val is ProductPackagingUnit) {
                                selectedUnit = val.unit;
                                baseUnitMultiplier = val.conversionFactor;
                                final cartonCost = selectedProduct!.purchaseCost.minorUnits * val.conversionFactor;
                                costController.text = (cartonCost / 100).toStringAsFixed(2);
                              }
                            });
                          }
                        },
                      ),
                    const SizedBox(height: 12),

                    // Quantity and Unit Cost
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.md,
                      children: [
                        TextField(
                          controller: qtyController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: context.tr('الكمية', 'Quantity'), isDense: true),
                        ),
                        TextField(
                          controller: costController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: context.tr('سعر الوحدة ($currencySymbol)', 'Unit Cost ($currencySymbol)'),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: discountController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: context.tr('خصم الصنف ($currencySymbol)', 'Line Discount ($currencySymbol)'),
                        isDense: true,
                      ),
                    ),
                    if (inputError != null) Text(inputError!, style: TextStyle(color: semantic.danger)),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogCtx), child: Text(context.tr('إلغاء', 'Cancel'))),
                FilledButton(
                  onPressed: () {
                    if (selectedProduct == null || selectedUnit == null) return;
                    final currency = selectedProduct!.purchaseCost.currency;
                    final Quantity qty;
                    final Money cost;
                    final Money disc;
                    try {
                      qty = parseQuantityInput(qtyController.text, scale: selectedUnit!.scale);
                      cost = Money(
                        parseQuantityInput(costController.text, scale: currency.scaleFactor).rawValue,
                        currency: currency,
                      );
                      final discountText = discountController.text.trim();
                      disc = Money(
                        discountText.isEmpty
                            ? 0
                            : parseQuantityInput(discountText, scale: currency.scaleFactor).rawValue,
                        currency: currency,
                      );
                      final extended =
                          BigInt.from(cost.minorUnits) * BigInt.from(qty.rawValue) ~/ BigInt.from(qty.scale);
                      if (!qty.isPositive ||
                          cost.isNegative ||
                          disc.isNegative ||
                          BigInt.from(disc.minorUnits) > extended ||
                          !extended.isValidInt) {
                        throw ArgumentError('Invalid purchase line');
                      }
                    } on ArgumentError {
                      setDialogState(
                        () => inputError = context.tr(
                          'أدخل كمية صالحة وسعراً وخصماً متوافقين',
                          'Enter a valid quantity, cost, and matching discount',
                        ),
                      );
                      return;
                    }

                    cubit.addItem(
                      selectedProduct!,
                      unit: selectedUnit!,
                      quantity: qty,
                      customCost: cost,
                      baseUnitMultiplier: baseUnitMultiplier,
                    );

                    if (disc.isPositive) {
                      final addedItem = cubit.state.cart.items.last;
                      cubit.updateItemDiscount(addedItem.id, disc);
                    }

                    Navigator.pop(dialogCtx);
                  },
                  child: Text(context.tr('إضافة', 'Add')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<PurchaseFormCubit, PurchaseFormState>(
      listener: (context, state) {
        if (state.cart.usesLineTax && _taxController.text.isNotEmpty) {
          _taxController.clear();
        }
        if (state.status == PurchaseFormStatus.success) {
          showAppSnackBar(
            context,
            context.tr(
              'تم حفظ وتوريد فاتورة المشتريات بنجاح وتحديث المخزون',
              'Purchase invoice saved and inventory updated successfully',
            ),
            type: AppSnackBarType.success,
          );
          final matches = GoRouter.of(context).routerDelegate.currentConfiguration.matches;
          final cameFromPurchasesList =
              matches.length >= 2 && matches[matches.length - 2].matchedLocation == '/purchases';
          if ((cameFromPurchasesList || widget.prefill != null) && context.canPop()) {
            context.pop(true);
          } else if (context.canPop()) {
            context.pushReplacement('/purchases');
          } else {
            context.go('/purchases');
          }
        } else if (state.status == PurchaseFormStatus.failure && state.errorMessage != null) {
          showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
        }
      },
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            title: AppBarTitle(
              icon: AppIcons.purchases,
              title: context.tr('فاتورة مشتريات وتوريد بضاعة', 'Purchase & Supply Invoice'),
              tone: AppTone.info,
            ),
            actions: [
              TextButton.icon(
                icon: Icon(AppIcons.close, color: AppSemanticColors.of(context).danger),
                label: Text(
                  context.tr('تفريغ', 'Clear'),
                  style: TextStyle(color: AppSemanticColors.of(context).danger),
                ),
                onPressed: state.cart.isEmpty ? null : () => context.read<PurchaseFormCubit>().clearCart(),
              ),
            ],
          ),
          body: AppSwitcher(
            child: state.status == PurchaseFormStatus.loading
                ? const LoadingView(items: 6, key: ValueKey('purchase-form-loading'))
                : KeyedSubtree(
                    key: const ValueKey('purchase-form-content'),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: PageContainer(
                        maxWidth: 960,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                            return constraints.maxWidth >= 768 * scale
                                ? _buildWideLayout(context, state)
                                : _buildMobileLayout(context, state);
                          },
                        ),
                      ),
                    ),
                  ),
          ),
          bottomNavigationBar: SafeArea(top: false, child: _buildBottomBar(context, state)),
        );
      },
    );
  }

  Widget _buildMobileLayout(BuildContext context, PurchaseFormState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StaggeredEntrance(index: 0, child: _buildSupplierCard(context, state)),
        const SizedBox(height: 12),
        StaggeredEntrance(index: 1, child: _buildInvoiceDetailsCard(context, state)),
        const SizedBox(height: 12),
        StaggeredEntrance(index: 2, child: _buildItemsListCard(context, state)),
        const SizedBox(height: 12),
        StaggeredEntrance(index: 3, child: _buildFinancialSummaryCard(context, state)),
        const SizedBox(height: 12),
        StaggeredEntrance(index: 4, child: _buildPaymentModeCard(context, state)),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildWideLayout(BuildContext context, PurchaseFormState state) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 6,
          child: Column(
            children: [
              StaggeredEntrance(index: 0, child: _buildSupplierCard(context, state)),
              const SizedBox(height: 12),
              StaggeredEntrance(index: 1, child: _buildInvoiceDetailsCard(context, state)),
              const SizedBox(height: 12),
              StaggeredEntrance(index: 2, child: _buildItemsListCard(context, state)),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 4,
          child: Column(
            children: [
              StaggeredEntrance(index: 3, child: _buildFinancialSummaryCard(context, state)),
              const SizedBox(height: 12),
              StaggeredEntrance(index: 4, child: _buildPaymentModeCard(context, state)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSupplierCard(BuildContext context, PurchaseFormState state) {
    final semantic = AppSemanticColors.of(context);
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
                Text(
                  context.tr('بيانات المورد', 'Supplier Details'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                TextButton.icon(
                  icon: const Icon(AppIcons.person, size: 18),
                  label: Text(context.tr('مورد جديد', 'New Supplier')),
                  onPressed: () async {
                    final createdId = await context.push<String>('/parties/suppliers/new');
                    if (!context.mounted) return;
                    await context.read<PurchaseFormCubit>().reloadSuppliers(selectSupplierId: createdId);
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Supplier>(
              key: ValueKey('${state.selectedSupplier?.id}:${state.suppliers.length}'),
              initialValue: state.selectedSupplier,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.tr('اختر المورد *', 'Select Supplier *'),
                prefixIcon: Icon(AppIcons.purchases, color: semantic.textSecondary),
                isDense: true,
              ),
              items: state.suppliers.map((s) {
                return DropdownMenuItem(
                  value: s,
                  child: Text(
                    context.tr(
                      '${s.name} (رصيده: ${context.formatMoney(s.currentBalance)})',
                      '${s.name} (Balance: ${context.formatMoney(s.currentBalance)})',
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (s) => context.read<PurchaseFormCubit>().setSupplier(s),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInvoiceDetailsCard(BuildContext context, PurchaseFormState state) {
    final semantic = AppSemanticColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('بيانات الفاتورة وشروط السداد', 'Invoice Details & Payment Terms'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 12),
            AdaptiveFormRow(
              minFieldWidth: 245,
              children: [
                TextField(
                  controller: _supplierInvoiceController,
                  decoration: InputDecoration(
                    labelText: context.tr('رقم فاتورة المورد', 'Supplier invoice number'),
                    prefixIcon: Icon(AppIcons.tag, color: semantic.textSecondary),
                    isDense: true,
                  ),
                  onChanged: (val) => context.read<PurchaseFormCubit>().setSupplierInvoiceNumber(val),
                ),
                DropdownButtonFormField<PurchasePaymentTerms>(
                  initialValue: state.cart.paymentTerms,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('شروط السداد', 'Payment Terms'),
                    prefixIcon: Icon(AppIcons.shifts, color: semantic.textSecondary),
                    isDense: true,
                  ),
                  items: PurchasePaymentTerms.values.map((term) {
                    return DropdownMenuItem(
                      value: term,
                      child: Text(term.localizedName(context.isEnglish), overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (t) {
                    if (t != null) {
                      context.read<PurchaseFormCubit>().setPaymentTerms(t);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsListCard(BuildContext context, PurchaseFormState state) {
    final semantic = AppSemanticColors.of(context);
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
                Text(
                  context.tr(
                    'أصناف الفاتورة (${state.cart.items.length})',
                    'Invoice Items (${state.cart.items.length})',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(AppIcons.add, size: 18),
                  label: Text(context.tr('إضافة صنف', 'Add Item')),
                  onPressed: () => _showAddItemDialog(context, state.products),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (state.cart.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: EmptyStateView(
                  icon: AppIcons.products,
                  title: context.tr(
                    'لم يتم إضافة أي أصناف بعد. اضغط "إضافة صنف" للبدء.',
                    'No items added yet. Tap "Add Item" to begin.',
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: state.cart.items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = state.cart.items[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.product.name,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.tr(
                            '${item.unit.name} • تكلفة الوحدة: ${context.formatMoney(item.unitCost)}',
                            '${item.unit.name} • Unit cost: ${context.formatMoney(item.unitCost)}',
                          ),
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        ),
                        LineTaxButton(
                          rule: item.taxRule,
                          onChanged: (rule) => context.read<PurchaseFormCubit>().setLineTax(item.id, rule),
                        ),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.sm,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: context.tr('تقليل الكمية', 'Decrease quantity'),
                                  icon: Icon(AppIcons.remove, size: 20, color: semantic.textSecondary),
                                  onPressed: () {
                                    final currentRaw = item.quantity.rawValue;
                                    if (currentRaw > 1) {
                                      context.read<PurchaseFormCubit>().updateItemQuantity(
                                        item.id,
                                        Quantity(currentRaw - 1, scale: item.quantity.scale),
                                      );
                                    } else {
                                      context.read<PurchaseFormCubit>().removeItem(item.id);
                                    }
                                  },
                                ),
                                Flexible(
                                  child: Text(
                                    item.quantity.toDouble().toStringAsFixed(item.unit.isFractional ? 2 : 0),
                                  ),
                                ),
                                IconButton(
                                  tooltip: context.tr('زيادة الكمية', 'Increase quantity'),
                                  icon: Icon(AppIcons.add, size: 20, color: semantic.textSecondary),
                                  onPressed: () {
                                    context.read<PurchaseFormCubit>().updateItemQuantity(
                                      item.id,
                                      Quantity(item.quantity.rawValue + 1, scale: item.quantity.scale),
                                    );
                                  },
                                ),
                              ],
                            ),
                            Text(
                              context.formatMoney(item.netTotal),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: semantic.textPrimary,
                              ),
                            ),
                            IconButton(
                              icon: Icon(AppIcons.delete, color: semantic.danger, size: 20),
                              tooltip: context.tr('حذف الصنف', 'Remove item'),
                              onPressed: () => context.read<PurchaseFormCubit>().removeItem(item.id),
                            ),
                          ],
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

  Widget _buildFinancialSummaryCard(BuildContext context, PurchaseFormState state) {
    final currencySymbol = state.cart.subtotal.currency.localizedSymbol(context.isEnglish);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('الملخص المالي للفاتورة', 'Invoice Financial Summary'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 12),
            _buildSummaryRow(
              context.tr('إجمالي الأصناف (قبل الخصم والضريبة):', 'Items subtotal (before discount & tax):'),
              context.formatMoney(state.cart.subtotal),
            ),
            const SizedBox(height: 8),
            AdaptiveFormRow(
              minFieldWidth: 185,
              children: [
                TextField(
                  controller: _discountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: context.tr('خصم عام ($currencySymbol)', 'General Discount ($currencySymbol)'),
                    isDense: true,
                  ),
                  onChanged: (val) {
                    final disc = double.tryParse(val) ?? 0.0;
                    context.read<PurchaseFormCubit>().applyInvoiceDiscount(
                      Money((disc * 100).round(), currency: state.currency),
                    );
                  },
                ),
                if (!state.cart.usesLineTax)
                  TextField(
                    controller: _taxController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: context.tr('ضريبة ($currencySymbol)', 'Tax ($currencySymbol)'),
                      isDense: true,
                    ),
                    onChanged: (val) {
                      final tax = double.tryParse(val) ?? 0.0;
                      context.read<PurchaseFormCubit>().setTaxAmount(
                        Money((tax * 100).round(), currency: state.currency),
                      );
                    },
                  ),
              ],
            ),
            if (state.cart.usesLineTax) ...[
              const SizedBox(height: 8),
              _buildSummaryRow(
                context.tr('ضريبة البنود المحسوبة:', 'Calculated line tax:'),
                context.formatMoney(state.cart.taxAmount),
              ),
            ],
            const Divider(height: 24),
            _buildSummaryRow(
              context.tr('الصافي المطلوب للمورد:', 'Net Due to Supplier:'),
              context.formatMoney(state.cart.total),
              isBold: true,
              valueColor: AppSemanticColors.of(context).info,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentModeCard(BuildContext context, PurchaseFormState state) {
    final semantic = AppSemanticColors.of(context);
    final currencySymbol = state.cart.total.currency.localizedSymbol(context.isEnglish);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('طريقة السداد وتوزيع المبلغ', 'Payment Method & Allocation'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 8),
            // Payment Mode selector
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<PurchasePaymentMode>(
                segments: [
                  ButtonSegment(value: PurchasePaymentMode.cash, label: Text(context.tr('كاش فوري', 'Cash'))),
                  ButtonSegment(value: PurchasePaymentMode.credit, label: Text(context.tr('آجل / شكك', 'Credit'))),
                  ButtonSegment(
                    value: PurchasePaymentMode.split,
                    label: Text(context.tr('دفعة ومتبقي', 'Partial')),
                  ),
                ],
                selected: {state.paymentMode},
                onSelectionChanged: (newSelection) {
                  context.read<PurchaseFormCubit>().setPaymentMode(newSelection.first);
                },
              ),
            ),
            const Divider(height: 24),
            if (state.paymentMode == PurchasePaymentMode.split) ...[
              TextField(
                controller: _splitPaidController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'المبلغ المدفوع كاش الآن ($currencySymbol)',
                    'Cash Paid Now ($currencySymbol)',
                  ),
                  isDense: true,
                ),
                onChanged: (val) {
                  final paid = double.tryParse(val) ?? 0.0;
                  context.read<PurchaseFormCubit>().setPaidAmount(
                    Money((paid * 100).round(), currency: state.currency),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
            if (state.effectivePaidAmount.isPositive) ...[
              DropdownButtonFormField<MoneyAccount>(
                initialValue: state.selectedMoneyAccount,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('الخزينة أو الحساب المسدد منه', 'Paid From Account'),
                  prefixIcon: Icon(AppIcons.wallet, color: semantic.textSecondary),
                  isDense: true,
                ),
                items: state.moneyAccounts.map((acc) {
                  return DropdownMenuItem(
                    value: acc,
                    child: Text(
                      context.tr(
                        '${acc.name} (رصيد: ${context.formatMoney(acc.currentBalance)})',
                        '${acc.name} (Balance: ${context.formatMoney(acc.currentBalance)})',
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (acc) {
                  if (acc != null) {
                    context.read<PurchaseFormCubit>().setMoneyAccount(acc);
                  }
                },
              ),
              const SizedBox(height: 8),
            ],
            _buildSummaryRow(
              context.tr('المدفوع حالياً:', 'Paid Now:'),
              context.formatMoney(state.effectivePaidAmount),
              valueColor: semantic.success,
            ),
            const SizedBox(height: 4),
            _buildSummaryRow(
              context.tr('المتبقي آجل على النشاط:', 'Remaining Supplier Balance:'),
              context.formatMoney(state.remainingAmount),
              valueColor: state.remainingAmount.isPositive ? semantic.danger : semantic.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isBold = false, Color? valueColor}) {
    final semantic = AppSemanticColors.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: AppSpacing.sm,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            fontSize: 13,
            color: isBold ? semantic.textPrimary : semantic.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
            fontSize: isBold ? 16 : 14,
            fontFeatures: AppTypography.tabularFigures,
            color: valueColor ?? semantic.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar(BuildContext context, PurchaseFormState state) {
    final semantic = AppSemanticColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        border: Border(top: BorderSide(color: semantic.gridDivider)),
        boxShadow: AppShadows.subtle(Theme.of(context).brightness),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('إجمالي الفاتورة', 'Invoice Total'),
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
              Text(
                context.formatMoney(state.cart.total),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 19,
                  fontFeatures: AppTypography.tabularFigures,
                  color: semantic.info,
                ),
              ),
            ],
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14)),
            icon: state.status == PurchaseFormStatus.submitting
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  )
                : const Icon(AppIcons.success),
            label: Text(
              state.status == PurchaseFormStatus.submitting
                  ? context.tr('جارٍ الحفظ والتوريد...', 'Saving & Receiving...')
                  : context.tr('حفظ وتوريد الفاتورة', 'Save & Receive Invoice'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            onPressed: state.status == PurchaseFormStatus.submitting || state.cart.isEmpty
                ? null
                : () {
                    context.read<PurchaseFormCubit>().submitPurchase(
                      notes: _notesController.text.trim().isNotEmpty ? _notesController.text.trim() : null,
                    );
                  },
          ),
        ],
      ),
    );
  }
}
