import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../domain/models/expense.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل المصروفات التشغيلية'),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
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
        icon: const Icon(AppIcons.add),
        label: const Text('مصروف جديد'),
      ),
      body: BlocBuilder<ExpensesListCubit, ExpensesListState>(
        builder: (context, state) {
          Widget content;
          if (state.isLoading) {
            content = const KeyedSubtree(
              key: ValueKey('loading'),
              child: LoadingView(items: 6),
            );
          } else {
            content = KeyedSubtree(
              key: const ValueKey('content'),
              child: _buildContent(context, state),
            );
          }
          return AppSwitcher(child: content);
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context, ExpensesListState state) {
    final semantic = AppSemanticColors.of(context);

    return Column(
      children: [
        // Metrics summary card
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
          child: AppCard(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إجمالي المصروفات',
                      style: TextStyle(fontSize: 13, color: semantic.textSecondary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'تكاليف التشغيل في الفترة',
                      style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                    ),
                  ],
                ),
                Text(
                  state.totalAmount.formatArabic(),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: semantic.danger,
                  ),
                ),
              ],
            ),
          ),
        ),

        // Category filter chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
          child: Row(
            children: [
              FilterChip(
                label: const Text('الكل'),
                selected: state.selectedCategoryId == null,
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
                    onSelected: (_) =>
                        context.read<ExpensesListCubit>().filterByCategory(isSelected ? null : cat.id),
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
              ? EmptyStateView(
                  icon: AppIcons.expenses,
                  title: 'لا توجد مصروفات مسجلة في هذه الفترة',
                  hint: 'سجّل أول مصروف تشغيلي لمتابعة تكاليف النشاط',
                  action: FilledButton.icon(
                    onPressed: () async {
                      await context.push('/expenses/new');
                      if (context.mounted && _merchantId != null) {
                        context.read<ExpensesListCubit>().loadExpenses(
                              merchantId: _merchantId,
                              branchId: _branchId,
                            );
                      }
                    },
                    icon: const Icon(AppIcons.add),
                    label: const Text('تسجيل أول مصروف'),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  itemCount: state.expenses.length,
                  separatorBuilder: (context, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final exp = state.expenses[index];
                    final cat = ExpenseCategory.findById(exp.categoryId);

                    return StaggeredEntrance(
                      index: index,
                      child: _buildExpenseCard(context, exp, cat),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildExpenseCard(BuildContext context, Expense exp, ExpenseCategory cat) {
    final semantic = AppSemanticColors.of(context);

    return AppCard(
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: semantic.dangerContainer,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(cat.icon, color: semantic.danger, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      exp.categoryName,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: semantic.textPrimary,
                      ),
                    ),
                    if (exp.moneyAccountName != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: semantic.innerTile,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          exp.moneyAccountName!,
                          style: TextStyle(fontSize: 10, color: semantic.textSecondary),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                if (exp.recipientName != null && exp.recipientName!.isNotEmpty)
                  Text(
                    'المستلم: ${exp.recipientName}',
                    style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                  ),
                if (exp.notes != null && exp.notes!.isNotEmpty)
                  Text(exp.notes!, style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                exp.amount.formatArabic(),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: semantic.danger,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${exp.expenseDate.year}/${exp.expenseDate.month}/${exp.expenseDate.day}',
                style: TextStyle(fontSize: 11, color: semantic.textSecondary),
              ),
            ],
          ),
          if (widget.reversalSessionId case final sessionId?) IconButton(
            icon: Icon(AppIcons.delete, size: 20, color: semantic.textSecondary),
            tooltip: 'حذف واسترداد',
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('حذف المصروف؟'),
                  content: Text(
                      'هل أنت متأكد من حذف هذا المصروف بقيمة ${exp.amount.formatArabic()}؟ سيتم استرداد المبلغ إلى الخزينة.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: semantic.danger,
                        foregroundColor: semantic.dangerContainer,
                      ),
                      child: const Text('تأكيد الحذف'),
                    ),
                  ],
                ),
              );

              if (confirm == true &&
                  context.mounted &&
                  getIt<StaffAuthService>().activeSession?.id == sessionId) {
                await context.read<ExpensesListCubit>().deleteExpense(exp.id);
              }
            },
          ),
        ],
      ),
    );
  }
}
