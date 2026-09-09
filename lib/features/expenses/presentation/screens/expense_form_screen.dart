import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../parties/domain/models/money_account.dart';
import '../cubit/expense_form_cubit.dart';
import '../cubit/expense_form_state.dart';

/// Screen for recording an operational expense ("صرفت").
class ExpenseFormScreen extends StatelessWidget {
  const ExpenseFormScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<ExpenseFormCubit>(),
      child: const _ExpenseFormContent(),
    );
  }
}

class _ExpenseFormContent extends StatefulWidget {
  const _ExpenseFormContent();

  @override
  State<_ExpenseFormContent> createState() => _ExpenseFormContentState();
}

class _ExpenseFormContentState extends State<_ExpenseFormContent> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _recipientController = TextEditingController();
  final _receiptController = TextEditingController();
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
    final merchant = await actRepo.getActiveMerchant();
    final branch = await actRepo.getActiveBranch();

    if (merchant != null && mounted) {
      setState(() {
        _merchantId = merchant.id;
        _branchId = branch?.id;
      });

      context.read<ExpenseFormCubit>().loadMoneyAccounts(
            merchantId: merchant.id,
            branchId: branch?.id,
          );
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _recipientController.dispose();
    _receiptController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تسجيل مصروف تشغيلي (صرفت)'),
          backgroundColor: AppTheme.roseDanger,
          actions: [
            IconButton(
              icon: const Icon(Icons.history_rounded),
              tooltip: 'سجل المصروفات',
              onPressed: () => context.push('/expenses'),
            ),
          ],
        ),
        body: BlocConsumer<ExpenseFormCubit, ExpenseFormState>(
          listener: (context, state) {
            if (state.errorMessage != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(state.errorMessage!), backgroundColor: AppTheme.roseDanger),
              );
            }
            if (state.isSuccess) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('تم تسجيل المصروف التشغيلي بنجاح وخصمه من الخزينة'),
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

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Categories selection card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.category_outlined, color: AppTheme.roseDanger),
                                SizedBox(width: 8),
                                Text(
                                  'بند ونوع المصروف *',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: state.categories.map((cat) {
                                final isSelected = state.selectedCategory.id == cat.id;
                                return ChoiceChip(
                                  avatar: Icon(
                                    cat.icon,
                                    size: 16,
                                    color: isSelected ? Colors.white : AppTheme.roseDanger,
                                  ),
                                  label: Text(cat.nameArabic),
                                  selected: isSelected,
                                  selectedColor: AppTheme.roseDanger,
                                  labelStyle: TextStyle(
                                    color: isSelected ? Colors.white : AppTheme.slatePrimary,
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                    fontSize: 12,
                                  ),
                                  onSelected: (selected) {
                                    if (selected) {
                                      context.read<ExpenseFormCubit>().selectCategory(cat);
                                    }
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Amount and Account details
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.account_balance_wallet_outlined, color: AppTheme.roseDanger),
                                SizedBox(width: 8),
                                Text(
                                  'المبلغ والخزينة المسحوب منها',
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
                                labelText: 'مبلغ المصروف (ج.م) *',
                                prefixIcon: Icon(Icons.attach_money),
                              ),
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              onChanged: (val) {
                                final d = double.tryParse(val) ?? 0.0;
                                context.read<ExpenseFormCubit>().setAmount(Money.fromMajor(d));
                              },
                              validator: (val) {
                                final d = double.tryParse(val ?? '') ?? 0.0;
                                if (d <= 0) return 'يرجى إدخال مبلغ صحيح أكبر من الصفر';
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Source account
                            DropdownButtonFormField<MoneyAccount>(
                              initialValue: state.selectedAccount,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'الخزينة المسحوب منها *',
                                prefixIcon: Icon(Icons.savings_outlined),
                              ),
                              items: state.moneyAccounts.map((acc) {
                                return DropdownMenuItem(
                                  value: acc,
                                  child: Text('${acc.name} (${acc.currentBalance.formatArabic()})'),
                                );
                              }).toList(),
                              onChanged: (acc) => context.read<ExpenseFormCubit>().selectAccount(acc),
                              validator: (val) => val == null ? 'يرجى اختيار الخزينة' : null,
                            ),
                            const SizedBox(height: 16),

                            // Payment method chips
                            const Text('طريقة الصرف:', style: TextStyle(fontSize: 13, color: AppTheme.slateSecondary)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                _buildMethodChip(context, state, 'cash', 'كاش من الدرج', Icons.money),
                                _buildMethodChip(context, state, 'wallet', 'محفظة إلكترونية', Icons.smartphone),
                                _buildMethodChip(context, state, 'instapay', 'إنستاباي', Icons.flash_on),
                                _buildMethodChip(context, state, 'bank_transfer', 'تحويل بنكي', Icons.account_balance),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Recipient & documentation
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.receipt_long_outlined, color: AppTheme.roseDanger),
                                SizedBox(width: 8),
                                Text(
                                  'بيانات الإيصال والمستلم',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _recipientController,
                              decoration: const InputDecoration(
                                labelText: 'اسم المستلم / المدفوع له (اختياري)',
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                              onChanged: (val) => context.read<ExpenseFormCubit>().setRecipient(val),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _receiptController,
                              decoration: const InputDecoration(
                                labelText: 'رقم الفاتورة أو وصل السداد (اختياري)',
                                prefixIcon: Icon(Icons.tag),
                              ),
                              onChanged: (val) => context.read<ExpenseFormCubit>().setReceiptNumber(val),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _notesController,
                              decoration: const InputDecoration(
                                labelText: 'ملاحظات وتفاصيل إضافية (اختياري)',
                                prefixIcon: Icon(Icons.notes),
                              ),
                              maxLines: 2,
                              onChanged: (val) => context.read<ExpenseFormCubit>().setNotes(val),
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
                                context.read<ExpenseFormCubit>().submitExpense(
                                      merchantId: _merchantId!,
                                      branchId: _branchId!,
                                    );
                              }
                            },
                      icon: state.isSubmitting
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.check_circle_outline),
                      label: const Text('تسجيل المصروف', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.roseDanger,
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
    ExpenseFormState state,
    String method,
    String label,
    IconData icon,
  ) {
    final isSelected = state.paymentMethod == method;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: isSelected ? Colors.white : AppTheme.slateSecondary),
      label: Text(label),
      selected: isSelected,
      selectedColor: AppTheme.roseDanger,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppTheme.slatePrimary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (selected) {
        if (selected) {
          context.read<ExpenseFormCubit>().setPaymentMethod(method);
        }
      },
    );
  }
}
