import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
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
  ModalRoute<dynamic>? _approvalRoute;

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
    final route = _approvalRoute;
    if (route != null && route.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    _amountController.dispose();
    _recipientController.dispose();
    _receiptController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تسجيل مصروف تشغيلي (صرفت)'),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.history),
            tooltip: 'سجل المصروفات',
            onPressed: () => context.push('/expenses'),
          ),
        ],
      ),
      body: BlocConsumer<ExpenseFormCubit, ExpenseFormState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
          }
          if (state.isSuccess) {
            showAppSnackBar(
              context,
              'تم تسجيل المصروف التشغيلي بنجاح وخصمه من الخزينة',
              type: AppSnackBarType.success,
            );
            context.pop(true);
          }
        },
        builder: (context, state) {
          final semantic = AppSemanticColors.of(context);
          if (state.isLoading) {
            return const LoadingView(items: 6);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: IgnorePointer(
              ignoring: state.isSubmitting,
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
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: semantic.dangerContainer,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Icon(AppIcons.category, color: semantic.danger, size: 20),
                              ),
                              const SizedBox(width: 8),
                              const Text(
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
                                ),
                                label: Text(cat.nameArabic),
                                selected: isSelected,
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
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: semantic.dangerContainer,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Icon(AppIcons.wallet, color: semantic.danger, size: 20),
                              ),
                              const SizedBox(width: 8),
                              const Text(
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
                              prefixIcon: Icon(AppIcons.price),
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
                              prefixIcon: Icon(AppIcons.treasury),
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
                          Text('طريقة الصرف:', style: TextStyle(fontSize: 13, color: semantic.textSecondary)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              _buildMethodChip(context, state, 'cash', 'كاش من الدرج', AppIcons.moneyOut),
                              _buildMethodChip(context, state, 'wallet', 'محفظة إلكترونية', AppIcons.wallet),
                              _buildMethodChip(context, state, 'instapay', 'إنستاباي', AppIcons.bolt),
                              _buildMethodChip(context, state, 'bank_transfer', 'تحويل بنكي', AppIcons.treasury),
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
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: semantic.dangerContainer,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Icon(AppIcons.sales, color: semantic.danger, size: 20),
                              ),
                              const SizedBox(width: 8),
                              const Text(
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
                              prefixIcon: Icon(AppIcons.person),
                            ),
                            onChanged: (val) => context.read<ExpenseFormCubit>().setRecipient(val),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _receiptController,
                            decoration: const InputDecoration(
                              labelText: 'رقم الفاتورة أو وصل السداد (اختياري)',
                              prefixIcon: Icon(AppIcons.tag),
                            ),
                            onChanged: (val) => context.read<ExpenseFormCubit>().setReceiptNumber(val),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _notesController,
                            decoration: const InputDecoration(
                              labelText: 'ملاحظات وتفاصيل إضافية (اختياري)',
                              prefixIcon: Icon(AppIcons.note),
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
                  FilledButton.icon(
                    onPressed: state.isSubmitting
                        ? null
                        : () {
                            if (_formKey.currentState!.validate() && _merchantId != null && _branchId != null) {
                              FocusScope.of(context).unfocus();
                              context.read<ExpenseFormCubit>().submitExpense(
                                    merchantId: _merchantId!,
                                    branchId: _branchId!,
                                    requestApproval: _requestApproval,
                                  );
                            }
                          },
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: state.isSubmitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(AppIcons.success),
                    label: const Text('تسجيل المصروف', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<String?> _requestApproval(PostingApprovalRequired review) async {
    if (!mounted) return null;
    final auth = getIt<StaffAuthService>();
    final sessionId = review.context.sessionId;
    if (auth.activeSession?.id != sessionId) return null;
    try {
      return await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final route = ModalRoute.of(dialogContext);
        _approvalRoute = route;
        void dismissIfSessionChanged() {
          if (auth.activeSession?.id != sessionId &&
              route != null && route.isActive) {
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
          child: ManagerOverrideDialog.forExpense(review),
        );
      },
      );
    } finally {
      _approvalRoute = null;
    }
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
      avatar: Icon(icon, size: 16),
      label: Text(label),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) {
          context.read<ExpenseFormCubit>().setPaymentMethod(method);
        }
      },
    );
  }
}
