import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/supplier.dart';
import '../cubit/disbursement_voucher_cubit.dart';
import '../cubit/disbursement_voucher_state.dart';

/// Screen for recording supplier disbursement voucher ("دفعت").
class DisbursementVoucherScreen extends StatelessWidget {
  final String? initialSupplierId;

  const DisbursementVoucherScreen({super.key, this.initialSupplierId});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<DisbursementVoucherCubit>(),
      child: _DisbursementVoucherContent(initialSupplierId: initialSupplierId),
    );
  }
}

class _DisbursementVoucherContent extends StatefulWidget {
  final String? initialSupplierId;

  const _DisbursementVoucherContent({this.initialSupplierId});

  @override
  State<_DisbursementVoucherContent> createState() => _DisbursementVoucherContentState();
}

class _DisbursementVoucherContentState extends State<_DisbursementVoucherContent> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _refController = TextEditingController();
  final _notesController = TextEditingController();

  String? _merchantId;
  String? _branchId;

  @override
  void initState() {
    super.initState();
    _loadPrerequisites();
  }

  Future<void> _loadPrerequisites() async {
    final actRepo = getIt<ActivationRepository>();
    final device = await actRepo.getActiveDevice();
    final branchId = device?.branchId;

    if (device != null && branchId != null && mounted) {
      setState(() {
        _merchantId = device.merchantId;
        _branchId = branchId;
      });

      context.read<DisbursementVoucherCubit>().loadInitialData(
            merchantId: device.merchantId,
            branchId: branchId,
            preselectedSupplierId: widget.initialSupplierId,
          );
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _refController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سند صرف وسداد مورد (دفعت)'),
          backgroundColor: AppTheme.amberWarning,
        ),
        body: BlocConsumer<DisbursementVoucherCubit, DisbursementVoucherState>(
          listener: (context, state) {
            if (state.errorMessage != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(state.errorMessage!), backgroundColor: AppTheme.roseDanger),
              );
            }
            if (state.isSuccess) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.paymentMethod == 'cheque' ? 'تم تسجيل الشيك بحالة معلق' : 'تم تسجيل سند الصرف والسداد بنجاح وتحديث الرصيد'),
                  backgroundColor: AppTheme.emeraldAction,
                ),
              );
              context.pop(true);
            }
          },
          builder: (context, state) {
            if (state.isLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            // Sync controller text if amount changed externally
            if (state.amount > Money.zero() && _amountController.text.isEmpty) {
              _amountController.text = state.amount.majorUnits.toStringAsFixed(2);
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Supplier selection card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.local_shipping_outlined, color: AppTheme.amberWarning),
                                SizedBox(width: 8),
                                Text(
                                  'المورد المدفوع له (الطرف الدائن)',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<Supplier>(
                              initialValue: state.selectedSupplier,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'اختر المورد',
                                prefixIcon: Icon(Icons.business_outlined),
                              ),
                              items: state.suppliers.map((s) {
                                return DropdownMenuItem<Supplier>(
                                  value: s,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(s.name, overflow: TextOverflow.ellipsis),
                                      Text(
                                        s.hasPayable
                                            ? 'مستحق له: ${s.currentBalance.formatArabic()}'
                                            : (s.hasAdvanceCredit ? 'رصيد لنا: ${s.currentBalance.formatArabic()}' : 'خالص'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: s.hasPayable ? AppTheme.amberWarning : AppTheme.emeraldAction,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (s) {
                                context.read<DisbursementVoucherCubit>().selectSupplier(s);
                                if (s != null && s.hasPayable) {
                                  _amountController.text = s.currentBalance.majorUnits.toStringAsFixed(2);
                                }
                              },
                              validator: (val) => val == null ? 'يرجى اختيار المورد' : null,
                            ),
                            if (state.selectedSupplier != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: state.selectedSupplier!.hasPayable
                                      ? AppTheme.amberLight
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'رصيد المستحقات: ${state.selectedSupplier!.currentBalance.formatArabic()}',
                                          style: const TextStyle(fontWeight: FontWeight.bold),
                                        ),
                                        Text(
                                          state.selectedSupplier!.hasPayable
                                              ? 'مستحقات للمورد واجبة السداد'
                                              : 'لا توجد مستحقات سابقة',
                                          style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                                        ),
                                      ],
                                    ),
                                    if (state.selectedSupplier!.hasPayable)
                                      TextButton.icon(
                                        onPressed: () {
                                          final fullDebt = state.selectedSupplier!.currentBalance;
                                          _amountController.text = fullDebt.majorUnits.toStringAsFixed(2);
                                          context.read<DisbursementVoucherCubit>().setAmount(fullDebt);
                                        },
                                        icon: const Icon(Icons.done_all, size: 16),
                                        label: const Text('كامل المستحق'),
                                        style: TextButton.styleFrom(foregroundColor: AppTheme.amberWarning),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Payment details card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.payments_outlined, color: AppTheme.amberWarning),
                                SizedBox(width: 8),
                                Text(
                                  'تفاصيل الصرف والمبلغ المدفوع',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            // Amount
                            TextFormField(
                              controller: _amountController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                labelText: 'المبلغ المدفوع (ج.م) *',
                                prefixIcon: Icon(Icons.attach_money),
                              ),
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              onChanged: (val) {
                                final d = double.tryParse(val) ?? 0.0;
                                context.read<DisbursementVoucherCubit>().setAmount(Money.fromMajor(d));
                              },
                              validator: (val) {
                                final d = double.tryParse(val ?? '') ?? 0.0;
                                if (d <= 0) return 'يرجى إدخال مبلغ صحيح أكبر من الصفر';
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Source money account
                            DropdownButtonFormField<MoneyAccount>(
                              key: ValueKey(state.paymentMethod == 'cheque'),
                              initialValue: state.selectedAccount,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'جهة الصرف (الخزينة / الحساب المسحوب منه) *',
                                prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                              ),
                              items: state.moneyAccounts.where((acc) => state.paymentMethod != 'cheque' || acc.type == MoneyAccountType.bank).map((acc) {
                                return DropdownMenuItem(
                                  value: acc,
                                  child: Text('${acc.name} (${acc.currentBalance.formatArabic()})'),
                                );
                              }).toList(),
                              onChanged: (acc) => context.read<DisbursementVoucherCubit>().selectAccount(acc),
                              validator: (val) => val == null ? 'يرجى اختيار جهة الصرف' : null,
                            ),
                            const SizedBox(height: 16),

                            // Payment method chips
                            const Text('طريقة الصرف / السداد:', style: TextStyle(fontSize: 13, color: AppTheme.slateSecondary)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                _buildMethodChip(context, state, 'cash', 'كاش من الدرج', Icons.money),
                                _buildMethodChip(context, state, 'instapay', 'إنستاباي', Icons.flash_on),
                                _buildMethodChip(context, state, 'wallet', 'محفظة إلكترونية', Icons.smartphone),
                                _buildMethodChip(context, state, 'bank_transfer', 'تحويل بنكي', Icons.account_balance),
                                _buildMethodChip(context, state, 'cheque', 'شيك', Icons.receipt_long),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // Reference number & notes
                            TextFormField(
                              controller: _refController,
                              decoration: InputDecoration(
                                labelText: state.paymentMethod == 'cheque' ? 'رقم الشيك *' : 'رقم الإيصال / الحوالة / العملية (اختياري)',
                                prefixIcon: Icon(Icons.tag),
                              ),
                              onChanged: (val) => context.read<DisbursementVoucherCubit>().setReference(val.trim()),
                              validator: (val) => state.paymentMethod == 'cheque' && (val == null || val.trim().isEmpty) ? 'يرجى إدخال رقم الشيك' : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _notesController,
                              decoration: const InputDecoration(
                                labelText: 'ملاحظات وتفاصيل إضافية (اختياري)',
                                prefixIcon: Icon(Icons.notes),
                              ),
                              maxLines: 2,
                              onChanged: (val) => context.read<DisbursementVoucherCubit>().setNotes(val.trim()),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Submit button
                    ElevatedButton.icon(
                      onPressed: state.isSubmitting
                          ? null
                          : () {
                              if (_formKey.currentState!.validate() && _merchantId != null && _branchId != null) {
                                context.read<DisbursementVoucherCubit>().submitVoucher(
                                      merchantId: _merchantId!,
                                      branchId: _branchId!,
                                    );
                              }
                            },
                      icon: state.isSubmitting
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.check_circle_outline),
                      label: const Text('تسجيل سند الصرف والسداد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.amberWarning,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMethodChip(
    BuildContext context,
    DisbursementVoucherState state,
    String method,
    String label,
    IconData icon,
  ) {
    final isSelected = state.paymentMethod == method;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: isSelected ? Colors.white : AppTheme.slateSecondary),
      label: Text(label),
      selected: isSelected,
      selectedColor: AppTheme.amberWarning,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppTheme.slatePrimary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (selected) {
        if (selected) {
          context.read<DisbursementVoucherCubit>().setPaymentMethod(method);
        }
      },
    );
  }
}
