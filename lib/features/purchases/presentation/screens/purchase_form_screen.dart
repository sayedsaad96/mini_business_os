import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_theme.dart';
import '../../../../app/widgets/line_tax_button.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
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
            return Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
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
                        Text(inputError!, style: const TextStyle(color: AppTheme.roseDanger)),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogCtx),
                    child: const Text('إلغاء'),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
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
                    child: const Text('إضافة', style: TextStyle(color: Colors.white)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: BlocConsumer<PurchaseFormCubit, PurchaseFormState>(
        listener: (context, state) {
          if (state.cart.usesLineTax && _taxController.text.isNotEmpty) {
            _taxController.clear();
          }
          if (state.status == PurchaseFormStatus.success) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تم حفظ وتوريد فاتورة المشتريات بنجاح وتحديث المخزون'),
                backgroundColor: AppTheme.emeraldAction,
              ),
            );
            context.go('/purchases');
          } else if (state.status == PurchaseFormStatus.failure && state.errorMessage != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.errorMessage!),
                backgroundColor: AppTheme.roseDanger,
              ),
            );
          }
        },
        builder: (context, state) {
          final isWide = MediaQuery.of(context).size.width >= 800;

          return Scaffold(
            appBar: AppBar(
              title: const Text('فاتورة مشتريات وتوريد بضاعة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              actions: [
                TextButton.icon(
                  icon: const Icon(Icons.clear_all, color: AppTheme.roseDanger),
                  label: const Text('تفريغ', style: TextStyle(color: AppTheme.roseDanger)),
                  onPressed: state.cart.isEmpty ? null : () => context.read<PurchaseFormCubit>().clearCart(),
                ),
              ],
            ),
            body: state.status == PurchaseFormStatus.loading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: isWide ? _buildWideLayout(context, state) : _buildMobileLayout(context, state),
                  ),
            bottomNavigationBar: _buildBottomBar(context, state),
          );
        },
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context, PurchaseFormState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSupplierCard(context, state),
        const SizedBox(height: 12),
        _buildInvoiceDetailsCard(context, state),
        const SizedBox(height: 12),
        _buildItemsListCard(context, state),
        const SizedBox(height: 12),
        _buildFinancialSummaryCard(context, state),
        const SizedBox(height: 12),
        _buildPaymentModeCard(context, state),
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
              _buildSupplierCard(context, state),
              const SizedBox(height: 12),
              _buildInvoiceDetailsCard(context, state),
              const SizedBox(height: 12),
              _buildItemsListCard(context, state),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 4,
          child: Column(
            children: [
              _buildFinancialSummaryCard(context, state),
              const SizedBox(height: 12),
              _buildPaymentModeCard(context, state),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSupplierCard(BuildContext context, PurchaseFormState state) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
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
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('مورد جديد'),
                  onPressed: () => context.push('/parties/suppliers/new'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Supplier>(
              initialValue: state.selectedSupplier,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'اختر المورد *',
                prefixIcon: Icon(Icons.local_shipping_outlined, color: AppTheme.slateSecondary),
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
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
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
                    decoration: const InputDecoration(
                      labelText: 'رقم فاتورة المورد (ورقية/إلكترونية)',
                      prefixIcon: Icon(Icons.tag, color: AppTheme.slateSecondary),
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
                    decoration: const InputDecoration(
                      labelText: 'شروط السداد',
                      prefixIcon: Icon(Icons.schedule, color: AppTheme.slateSecondary),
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
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('أصناف الفاتورة (${state.cart.items.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('إضافة صنف'),
                  onPressed: () => _showAddItemDialog(context, state.products),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (state.cart.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 32),
                alignment: Alignment.center,
                child: const Column(
                  children: [
                    Icon(Icons.inventory_2_outlined, size: 48, color: Color(0xFFCBD5E1)),
                    SizedBox(height: 8),
                    Text('لم يتم إضافة أي أصناف بعد. اضغط "إضافة صنف" للبدء.', style: TextStyle(color: AppTheme.slateSecondary)),
                  ],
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
                              Text(item.product.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              const SizedBox(height: 2),
                              Text(
                                '${item.unit.name} • تكلفة الوحدة: ${item.unitCost.formatted}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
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
                              icon: const Icon(Icons.remove_circle_outline, size: 20),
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
                              icon: const Icon(Icons.add_circle_outline, size: 20),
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
                        Text(item.netTotal.formatted, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: AppTheme.roseDanger, size: 20),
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
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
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
              valueColor: const Color(0xFF0284C7),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentModeCard(BuildContext context, PurchaseFormState state) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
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
                decoration: const InputDecoration(
                  labelText: 'الخزينة / الحساب المسدد منه',
                  prefixIcon: Icon(Icons.account_balance_wallet_outlined, color: AppTheme.slateSecondary),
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
            _buildSummaryRow('المدفوع حالياً:', state.effectivePaidAmount.formatted, valueColor: AppTheme.emeraldAction),
            const SizedBox(height: 4),
            _buildSummaryRow(
              'المتبقي آجل على النشاط:',
              state.remainingAmount.formatted,
              valueColor: state.remainingAmount > Money.zero() ? AppTheme.roseDanger : AppTheme.slateSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isBold = false, Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontWeight: isBold ? FontWeight.bold : FontWeight.normal, fontSize: 13),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            fontSize: isBold ? 16 : 14,
            color: valueColor ?? AppTheme.slatePrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar(BuildContext context, PurchaseFormState state) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('إجمالي الفاتورة', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                Text(state.cart.total.formatted, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF0284C7))),
              ],
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: state.status == PurchaseFormStatus.submitting
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.check_circle_outline),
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
