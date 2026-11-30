import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/widgets/line_tax_button.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/models/supplier.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/product_packaging_unit.dart';
import '../../../products/domain/models/unit.dart';
import '../../domain/models/purchase_invoice.dart';
import '../cubit/purchase_form_cubit.dart';
import '../cubit/purchase_form_state.dart';

class PurchaseFormScreen extends StatelessWidget {
  const PurchaseFormScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PurchaseFormCubit>(
      create: (_) => getIt<PurchaseFormCubit>()..init(),
      child: const _PurchaseFormScreenView(),
    );
  }
}

class _PurchaseFormScreenView extends StatefulWidget {
  const _PurchaseFormScreenView();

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
            return AlertDialog(
              title: const Text('إضافة صنف للفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Product selector
                    DropdownButtonFormField<Product>(
                      initialValue: selectedProduct,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الصنف / المنتج', isDense: true),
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
                        decoration: const InputDecoration(labelText: 'وحدة الشراء', isDense: true),
                        items: [
                          DropdownMenuItem(
                            value: selectedProduct!.baseUnit,
                            child: Text('${selectedProduct!.baseUnit.name} (أساسية)', overflow: TextOverflow.ellipsis),
                          ),
                          ...selectedProduct!.packagingUnits.map((pkg) {
                            return DropdownMenuItem(
                              value: pkg,
                              child: Text('${pkg.unit.name} (${pkg.conversionFactor} ${selectedProduct!.baseUnit.name})', overflow: TextOverflow.ellipsis),
                            );
                          }),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() {
                              if (val is Unit) {
                                selectedUnit = val;
                                baseUnitMultiplier = 1;
                                costController.text = (selectedProduct!.purchaseCost.minorUnits / 100).toStringAsFixed(2);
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
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'الكمية', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: costController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'سعر الوحدة (ج.م)', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: discountController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'خصم الصنف (ج.م)', isDense: true),
                    ),
                    if (inputError != null)
                      Text(inputError!, style: TextStyle(color: semantic.danger)),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('إلغاء'),
                ),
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
                      disc = Money(discountText.isEmpty ? 0 : parseQuantityInput(
                        discountText, scale: currency.scaleFactor,
                      ).rawValue, currency: currency);
                      final extended = BigInt.from(cost.minorUnits) * BigInt.from(qty.rawValue) ~/ BigInt.from(qty.scale);
                      if (!qty.isPositive || cost.isNegative || disc.isNegative ||
                          BigInt.from(disc.minorUnits) > extended || !extended.isValidInt) {
                        throw ArgumentError('Invalid purchase line');
                      }
                    } on ArgumentError {
                      setDialogState(() => inputError = 'أدخل كمية صالحة وسعرًا وخصمًا متوافقين');
                      return;
                    }

                    cubit.addItem(
                      selectedProduct!,
                      unit: selectedUnit!,
                      quantity: qty,
                      customCost: cost,
                      baseUnitMultiplier: baseUnitMultiplier,
                    );

                    if (disc > Money.zero()) {
                      final addedItem = cubit.state.cart.items.last;
                      cubit.updateItemDiscount(addedItem.id, disc);
                    }

                    Navigator.pop(dialogCtx);
                  },
                  child: const Text('إضافة'),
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
            'تم حفظ وتوريد فاتورة المشتريات بنجاح وتحديث المخزون',
            type: AppSnackBarType.success,
          );
          context.go('/purchases');
        } else if (state.status == PurchaseFormStatus.failure && state.errorMessage != null) {
          showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
        }
      },
      builder: (context, state) {
        final isWide = MediaQuery.of(context).size.width >= 800;

        return Scaffold(
          appBar: AppBar(
            title: const Text('فاتورة مشتريات وتوريد بضاعة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            actions: [
              TextButton.icon(
                icon: Icon(AppIcons.close, color: AppSemanticColors.of(context).danger),
                label: Text('تفريغ', style: TextStyle(color: AppSemanticColors.of(context).danger)),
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
                      padding: const EdgeInsets.all(16),
                      child: isWide ? _buildWideLayout(context, state) : _buildMobileLayout(context, state),
                    ),
                  ),
          ),
          bottomNavigationBar: _buildBottomBar(context, state),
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('بيانات المورد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                TextButton.icon(
                  icon: const Icon(AppIcons.person, size: 18),
                  label: const Text('مورد جديد'),
                  onPressed: () => context.push('/parties/suppliers/new'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Supplier>(
              initialValue: state.selectedSupplier,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'اختر المورد *',
                prefixIcon: Icon(AppIcons.purchases, color: semantic.textSecondary),
                isDense: true,
              ),
              items: state.suppliers.map((s) {
                return DropdownMenuItem(
                  value: s,
                  child: Text('${s.name} (رصيده: ${s.currentBalance.formatted})', overflow: TextOverflow.ellipsis),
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
            const Text('بيانات الفاتورة وشروط السداد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _supplierInvoiceController,
                    decoration: InputDecoration(
                      labelText: 'رقم فاتورة المورد (ورقية/إلكترونية)',
                      prefixIcon: Icon(AppIcons.tag, color: semantic.textSecondary),
                      isDense: true,
                    ),
                    onChanged: (val) => context.read<PurchaseFormCubit>().setSupplierInvoiceNumber(val),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<PurchasePaymentTerms>(
                    initialValue: state.cart.paymentTerms,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'شروط السداد',
                      prefixIcon: Icon(AppIcons.shifts, color: semantic.textSecondary),
                      isDense: true,
                    ),
                    items: PurchasePaymentTerms.values.map((term) {
                      return DropdownMenuItem(
                        value: term,
                        child: Text(term.arabicName, overflow: TextOverflow.ellipsis),
                      );
                    }).toList(),
                    onChanged: (t) {
                      if (t != null) {
                        context.read<PurchaseFormCubit>().setPaymentTerms(t);
                      }
                    },
                  ),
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('أصناف الفاتورة (${state.cart.items.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(AppIcons.add, size: 18),
                  label: const Text('إضافة صنف'),
                  onPressed: () => _showAddItemDialog(context, state.products),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (state.cart.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: EmptyStateView(
                  icon: AppIcons.products,
                  title: 'لم يتم إضافة أي أصناف بعد. اضغط "إضافة صنف" للبدء.',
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
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.product.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary)),
                              const SizedBox(height: 2),
                              Text(
                                '${item.unit.name} • تكلفة الوحدة: ${item.unitCost.formatted}',
                                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                              ),
                              LineTaxButton(
                                rule: item.taxRule,
                                onChanged: (rule) => context.read<PurchaseFormCubit>().setLineTax(item.id, rule),
                              ),
                            ],
                          ),
                        ),
                        // Qty controls
                        Row(
                          children: [
                            IconButton(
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
                            Text(item.quantity.toDouble().toStringAsFixed(item.unit.isFractional ? 2 : 0)),
                            IconButton(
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
                        const SizedBox(width: 8),
                        Text(item.netTotal.formatted, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary)),
                        IconButton(
                          icon: Icon(AppIcons.delete, color: semantic.danger, size: 20),
                          onPressed: () => context.read<PurchaseFormCubit>().removeItem(item.id),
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('الملخص المالي للفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            _buildSummaryRow('إجمالي الأصناف (قبل الخصم والضريبة):', state.cart.subtotal.formatted),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _discountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'خصم عام (ج.م)', isDense: true),
                    onChanged: (val) {
                      final disc = double.tryParse(val) ?? 0.0;
                      context.read<PurchaseFormCubit>().applyInvoiceDiscount(Money((disc * 100).round()));
                    },
                  ),
                ),
                const SizedBox(width: 8),
                if (!state.cart.usesLineTax) Expanded(
                  child: TextField(
                    controller: _taxController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'ضريبة (ج.م)', isDense: true),
                    onChanged: (val) {
                      final tax = double.tryParse(val) ?? 0.0;
                      context.read<PurchaseFormCubit>().setTaxAmount(Money((tax * 100).round()));
                    },
                  ),
                ),
              ],
            ),
            if (state.cart.usesLineTax) ...[
              const SizedBox(height: 8),
              _buildSummaryRow('ضريبة البنود المحسوبة:', state.cart.taxAmount.formatted),
            ],
            const Divider(height: 24),
            _buildSummaryRow(
              'الصافي المطلوب للمورد:',
              state.cart.total.formatted,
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('طريقة السداد وتوزيع المبلغ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 8),
            // Payment Mode selector
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<PurchasePaymentMode>(
                segments: const [
                  ButtonSegment(value: PurchasePaymentMode.cash, label: Text('كاش فوري')),
                  ButtonSegment(value: PurchasePaymentMode.credit, label: Text('آجل / شكك')),
                  ButtonSegment(value: PurchasePaymentMode.split, label: Text('دفعة ومتبقي')),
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
                decoration: const InputDecoration(
                  labelText: 'المبلغ المدفوع كاش الآن (ج.م)',
                  isDense: true,
                ),
                onChanged: (val) {
                  final paid = double.tryParse(val) ?? 0.0;
                  context.read<PurchaseFormCubit>().setPaidAmount(Money((paid * 100).round()));
                },
              ),
              const SizedBox(height: 8),
            ],
            if (state.effectivePaidAmount > Money.zero()) ...[
              DropdownButtonFormField<MoneyAccount>(
                initialValue: state.selectedMoneyAccount,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'الخزينة / الحساب المسدد منه',
                  prefixIcon: Icon(AppIcons.wallet, color: semantic.textSecondary),
                  isDense: true,
                ),
                items: state.moneyAccounts.map((acc) {
                  return DropdownMenuItem(
                    value: acc,
                    child: Text('${acc.name} (رصيد: ${acc.currentBalance.formatted})', overflow: TextOverflow.ellipsis),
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
            _buildSummaryRow('المدفوع حالياً:', state.effectivePaidAmount.formatted, valueColor: semantic.success),
            const SizedBox(height: 4),
            _buildSummaryRow(
              'المتبقي آجل على النشاط:',
              state.remainingAmount.formatted,
              valueColor: state.remainingAmount > Money.zero() ? semantic.danger : semantic.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isBold = false, Color? valueColor}) {
    final semantic = AppSemanticColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              fontSize: 13,
              color: isBold ? semantic.textPrimary : semantic.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            fontSize: isBold ? 16 : 14,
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
        border: Border(top: BorderSide(color: semantic.cardBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('إجمالي الفاتورة', style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                Text(state.cart.total.formatted, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: semantic.info)),
              ],
            ),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            ),
            icon: state.status == PurchaseFormStatus.submitting
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary),
                  )
                : const Icon(AppIcons.success),
            label: Text(
              state.status == PurchaseFormStatus.submitting ? 'جارٍ الحفظ والتوريد...' : 'حفظ وتوريد الفاتورة',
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
