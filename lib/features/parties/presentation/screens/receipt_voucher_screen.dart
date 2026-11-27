import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/money_account.dart';
import '../cubit/receipt_voucher_cubit.dart';
import '../cubit/receipt_voucher_state.dart';

/// Screen for recording customer collection voucher ("قبضت").
class ReceiptVoucherScreen extends StatelessWidget {
  final String? initialCustomerId;

  const ReceiptVoucherScreen({super.key, this.initialCustomerId});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<ReceiptVoucherCubit>(),
      child: _ReceiptVoucherContent(initialCustomerId: initialCustomerId),
    );
  }
}

class _ReceiptVoucherContent extends StatefulWidget {
  final String? initialCustomerId;

  const _ReceiptVoucherContent({this.initialCustomerId});

  @override
  State<_ReceiptVoucherContent> createState() => _ReceiptVoucherContentState();
}

class _ReceiptVoucherContentState extends State<_ReceiptVoucherContent> {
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

      context.read<ReceiptVoucherCubit>().loadInitialData(
            merchantId: device.merchantId,
            branchId: branchId,
            preselectedCustomerId: widget.initialCustomerId,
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
          title: const Text('سند قبض نقدية وتحصيل (قبضت)'),
          backgroundColor: const Color(0xFF0D9488),
        ),
        body: BlocConsumer<ReceiptVoucherCubit, ReceiptVoucherState>(
          listener: (context, state) {
            if (state.errorMessage != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(state.errorMessage!), backgroundColor: AppTheme.roseDanger),
              );
            }
            if (state.isSuccess) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.paymentMethod == 'cheque' ? 'تم تسجيل الشيك بحالة معلق' : 'تم تسجيل سند القبض بنجاح وتحديث الرصيد'),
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

            // Sync controller text if amount changed externally (e.g. auto filled)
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
                    // Customer selection card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.person_outline, color: Color(0xFF0D9488)),
                                SizedBox(width: 8),
                                Text(
                                  'العميل المستلم منه (الطرف المدين)',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<Customer>(
                              initialValue: state.selectedCustomer,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'اختر العميل',
                                prefixIcon: Icon(Icons.people_alt_outlined),
                              ),
                              items: state.customers.map((c) {
                                return DropdownMenuItem<Customer>(
                                  value: c,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(c.name, overflow: TextOverflow.ellipsis),
                                      Text(
                                        c.isDebtor
                                            ? 'عليه: ${c.currentBalance.formatArabic()}'
                                            : (c.isCreditor ? 'له: ${c.currentBalance.formatArabic()}' : 'خالص'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: c.isDebtor ? AppTheme.amberWarning : AppTheme.emeraldAction,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (c) {
                                context.read<ReceiptVoucherCubit>().selectCustomer(c);
                                if (c != null && c.isDebtor) {
                                  _amountController.text = c.currentBalance.majorUnits.toStringAsFixed(2);
                                }
                              },
                              validator: (val) => val == null ? 'يرجى اختيار العميل' : null,
                            ),
                            if (state.selectedCustomer != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: state.selectedCustomer!.isDebtor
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
                                          'رصيد الحساب الحالي: ${state.selectedCustomer!.currentBalance.formatArabic()}',
                                          style: const TextStyle(fontWeight: FontWeight.bold),
                                        ),
                                        Text(
                                          state.selectedCustomer!.isDebtor
                                              ? 'مستحق عليه ديون سابقة'
                                              : 'لا توجد ديون مستحقة عليه',
                                          style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                                        ),
                                      ],
                                    ),
                                    if (state.selectedCustomer!.isDebtor)
                                      TextButton.icon(
                                        onPressed: () {
                                          final fullDebt = state.selectedCustomer!.currentBalance;
                                          _amountController.text = fullDebt.majorUnits.toStringAsFixed(2);
                                          context.read<ReceiptVoucherCubit>().setAmount(fullDebt);
                                        },
                                        icon: const Icon(Icons.done_all, size: 16),
                                        label: const Text('كامل المستحق'),
                                        style: TextButton.styleFrom(foregroundColor: const Color(0xFF0D9488)),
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
                                Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF0D9488)),
                                SizedBox(width: 8),
                                Text(
                                  'تفاصيل التحصيل والمبلغ',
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
                                labelText: 'المبلغ المقبوض (ج.م) *',
                                prefixIcon: Icon(Icons.attach_money),
                              ),
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              onChanged: (val) {
                                final d = double.tryParse(val) ?? 0.0;
                                context.read<ReceiptVoucherCubit>().setAmount(Money.fromMajor(d));
                              },
                              validator: (val) {
                                final d = double.tryParse(val ?? '') ?? 0.0;
                                if (d <= 0) return 'يرجى إدخال مبلغ صحيح أكبر من الصفر';
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Target money account
                            DropdownButtonFormField<MoneyAccount>(
                              key: ValueKey(state.paymentMethod == 'cheque'),
                              initialValue: state.selectedAccount,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'جهة استلام النقدية (الخزينة / الحساب) *',
                                prefixIcon: Icon(Icons.savings_outlined),
                              ),
                              items: state.moneyAccounts.where((acc) => state.paymentMethod != 'cheque' || acc.type == MoneyAccountType.bank).map((acc) {
                                return DropdownMenuItem(
                                  value: acc,
                                  child: Text('${acc.name} (${acc.currentBalance.formatArabic()})'),
                                );
                              }).toList(),
                              onChanged: (acc) => context.read<ReceiptVoucherCubit>().selectAccount(acc),
                              validator: (val) => val == null ? 'يرجى اختيار الخزينة' : null,
                            ),
                            const SizedBox(height: 16),

                            // Payment method chips
                            const Text('طريقة القبض / التحصيل:', style: TextStyle(fontSize: 13, color: AppTheme.slateSecondary)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                _buildMethodChip(context, state, 'cash', 'كاش (نقدي)', Icons.money),
                                _buildMethodChip(context, state, 'instapay', 'إنستاباي', Icons.flash_on),
                                _buildMethodChip(context, state, 'wallet', 'محفظة (فودافون كاش)', Icons.smartphone),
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
                              onChanged: (val) => context.read<ReceiptVoucherCubit>().setReference(val.trim()),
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
                              onChanged: (val) => context.read<ReceiptVoucherCubit>().setNotes(val.trim()),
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
                                context.read<ReceiptVoucherCubit>().submitVoucher(
                                      merchantId: _merchantId!,
                                      branchId: _branchId!,
                                    );
                              }
                            },
                      icon: state.isSubmitting
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.check_circle_outline),
                      label: const Text('تسجيل سند القبض', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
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
    ReceiptVoucherState state,
    String method,
    String label,
    IconData icon,
  ) {
    final isSelected = state.paymentMethod == method;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: isSelected ? Colors.white : AppTheme.slateSecondary),
      label: Text(label),
      selected: isSelected,
      selectedColor: const Color(0xFF0D9488),
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppTheme.slatePrimary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (selected) {
        if (selected) {
          context.read<ReceiptVoucherCubit>().setPaymentMethod(method);
        }
      },
    );
  }
}
