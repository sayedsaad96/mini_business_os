import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../domain/models/expense_category.dart';
import '../cubit/expenses_list_cubit.dart';
import '../cubit/expenses_list_state.dart';

/// Screen displaying the history of operational expenses ("سجل المصروفات").
class ExpensesListScreen extends StatelessWidget {
  const ExpensesListScreen({super.key, this.reversalSessionId});

  final String? reversalSessionId;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<ExpensesListCubit>(),
      child: _ExpensesListContent(reversalSessionId: reversalSessionId),
    );
  }
}

class _ExpensesListContent extends StatefulWidget {
  const _ExpensesListContent({required this.reversalSessionId});

  final String? reversalSessionId;

  @override
  State<_ExpensesListContent> createState() => _ExpensesListContentState();
}

class _ExpensesListContentState extends State<_ExpensesListContent> {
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

      context.read<ExpensesListCubit>().loadExpenses(
            merchantId: merchant.id,
            branchId: branch?.id,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل المصروفات التشغيلية'),
          backgroundColor: AppTheme.roseDanger,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث',
              onPressed: () {
                if (_merchantId != null) {
                  context.read<ExpensesListCubit>().loadExpenses(
                        merchantId: _merchantId,
                        branchId: _branchId,
                      );
                }
              },
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            await context.push('/expenses/new');
            if (context.mounted && _merchantId != null) {
              context.read<ExpensesListCubit>().loadExpenses(
                    merchantId: _merchantId,
                    branchId: _branchId,
                  );
            }
          },
          icon: const Icon(Icons.add),
          label: const Text('مصروف جديد'),
          backgroundColor: AppTheme.roseDanger,
          foregroundColor: Colors.white,
        ),
        body: BlocBuilder<ExpensesListCubit, ExpensesListState>(
          builder: (context, state) {
            if (state.isLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            return Column(
              children: [
                // Metrics summary banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  color: AppTheme.roseLight,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'إجمالي المصروفات',
                            style: TextStyle(fontSize: 13, color: AppTheme.slateSecondary),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'تكاليف التشغيل في الفترة',
                            style: TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                          ),
                        ],
                      ),
                      Text(
                        state.totalAmount.formatArabic(),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.roseDanger,
                        ),
                      ),
                    ],
                  ),
                ),

                // Category filter chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('الكل'),
                        selected: state.selectedCategoryId == null,
                        selectedColor: AppTheme.roseLight,
                        onSelected: (_) => context.read<ExpensesListCubit>().filterByCategory(null),
                      ),
                      const SizedBox(width: 8),
                      ...ExpenseCategory.standardCategories.map((cat) {
                        final isSelected = state.selectedCategoryId == cat.id;
                        return Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: FilterChip(
                            label: Text(cat.nameArabic),
                            selected: isSelected,
                            selectedColor: AppTheme.roseLight,
                            onSelected: (_) => context.read<ExpensesListCubit>().filterByCategory(isSelected ? null : cat.id),
                          ),
                        );
                      }),
                    ],
                  ),
                ),

                const Divider(height: 1),

                // List of expenses
                Expanded(
                  child: state.expenses.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 64, color: AppTheme.slateSecondary.withValues(alpha: 0.4)),
                              const SizedBox(height: 12),
                              const Text('لا توجد مصروفات مسجلة في هذه الفترة', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 16)),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  await context.push('/expenses/new');
                                  if (context.mounted && _merchantId != null) {
                                    context.read<ExpensesListCubit>().loadExpenses(merchantId: _merchantId, branchId: _branchId);
                                  }
                                },
                                icon: const Icon(Icons.add),
                                label: const Text('تسجيل أول مصروف'),
                                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.roseDanger, foregroundColor: Colors.white),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: state.expenses.length,
                          separatorBuilder: (context, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final exp = state.expenses[index];
                            final cat = ExpenseCategory.findById(exp.categoryId);

                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      backgroundColor: AppTheme.roseLight,
                                      child: Icon(cat.icon, color: AppTheme.roseDanger, size: 22),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(exp.categoryName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                              if (exp.moneyAccountName != null) ...[
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF1F5F9),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(exp.moneyAccountName!, style: const TextStyle(fontSize: 10, color: AppTheme.slateSecondary)),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          if (exp.recipientName != null && exp.recipientName!.isNotEmpty)
                                            Text('المستلم: ${exp.recipientName}', style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                                          if (exp.notes != null && exp.notes!.isNotEmpty)
                                            Text(exp.notes!, style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          exp.amount.formatArabic(),
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.roseDanger),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${exp.expenseDate.year}/${exp.expenseDate.month}/${exp.expenseDate.day}',
                                          style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                                        ),
                                      ],
                                    ),
                                    if (widget.reversalSessionId case final sessionId?) IconButton(
                                      icon: const Icon(Icons.delete_outline, size: 20, color: AppTheme.slateSecondary),
                                      tooltip: 'حذف واسترداد',
                                      onPressed: () async {
                                        final confirm = await showDialog<bool>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text('حذف المصروف؟'),
                                            content: Text('هل أنت متأكد من حذف هذا المصروف بقيمة ${exp.amount.formatArabic()}؟ سيتم استرداد المبلغ إلى الخزينة.'),
                                            actions: [
                                              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                                              ElevatedButton(
                                                onPressed: () => Navigator.pop(ctx, true),
                                                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.roseDanger, foregroundColor: Colors.white),
                                                child: const Text('تأكيد الحذف'),
                                              ),
                                            ],
                                          ),
                                        );

                                        if (confirm == true && context.mounted &&
                                            getIt<StaffAuthService>().activeSession?.id == sessionId) {
                                          await context.read<ExpensesListCubit>().deleteExpense(exp.id);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
