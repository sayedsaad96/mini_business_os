import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
import '../../domain/models/return_enums.dart';
import '../cubit/return_cubit.dart';
import '../cubit/return_state.dart';
import '../widgets/return_quantity_button.dart';

class ReturnFormScreen extends StatelessWidget {
  final String? saleId;
  final String? purchaseId;

  const ReturnFormScreen({
    super.key,
    this.saleId,
    this.purchaseId,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ReturnCubit>(
      create: (_) => getIt<ReturnCubit>(),
      child: _ReturnFormScreenView(
        saleId: saleId,
        purchaseId: purchaseId,
      ),
    );
  }
}

class _ReturnFormScreenView extends StatefulWidget {
  final String? saleId;
  final String? purchaseId;

  const _ReturnFormScreenView({
    this.saleId,
    this.purchaseId,
  });

  @override
  State<_ReturnFormScreenView> createState() => _ReturnFormScreenViewState();
}

class _ReturnFormScreenViewState extends State<_ReturnFormScreenView> {
  final TextEditingController _notesController = TextEditingController();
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
    final device = await actRepo.getActiveDevice();
    final branchId = device?.branchId;

    if (!mounted || device == null || branchId == null) return;
    final merchantId = device.merchantId;
    setState(() {
      _merchantId = merchantId;
      _branchId = branchId;
    });

    final cubit = context.read<ReturnCubit>();
    if (widget.saleId != null) {
      await cubit.loadForSale(saleId: widget.saleId!, merchantId: merchantId, branchId: branchId);
    } else if (widget.purchaseId != null) {
      await cubit.loadForPurchase(purchaseId: widget.purchaseId!, merchantId: merchantId, branchId: branchId);
    } else {
      await cubit.loadDirectReturnPrerequisites(merchantId: merchantId, branchId: branchId);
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
    _notesController.dispose();
    super.dispose();
  }

  Future<String?> _requestApproval(PostingApprovalRequired review) async {
    if (!mounted) return null;
    final auth = getIt<StaffAuthService>();
    final sessionId = review.context.sessionId;
    if (auth.activeSession?.id != sessionId) return null;
    try {
      final result = await showDialog<String>(context: context, barrierDismissible: false, builder: (dialogContext) {
        final route = ModalRoute.of(dialogContext);
        _approvalRoute = route;
        void dismiss() {
          if (auth.activeSession?.id != sessionId && route != null && route.isActive) route.navigator?.removeRoute(route);
        }
        if (auth.activeSession?.id != sessionId) {
          WidgetsBinding.instance.addPostFrameCallback((_) => dismiss());
          return const SizedBox.shrink();
        }
        return BlocListener<StaffAuthCubit, StaffAuthState>(
          bloc: getIt<StaffAuthCubit>(), listener: (_, _) => dismiss(),
          child: ManagerOverrideDialog.forReturn(review),
        );
      });
      return mounted && auth.activeSession?.id == sessionId ? result : null;
    } finally {
      _approvalRoute = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ReturnCubit, ReturnState>(
      listener: (context, state) {
        if (state.errorMessage != null) {
          showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
        }
        if (state.isSuccess) {
          showAppSnackBar(context, 'تم حفظ ومعالجة المرتجع بنجاح', type: AppSnackBarType.success);
          context.pop(true);
        }
      },
      builder: (context, state) {
        final isSale = state.returnType == ReturnType.saleReturn;
        final title = isSale ? 'تسجيل مرتجع مبيعات' : 'تسجيل مرتجع مشتريات (للمورد)';

        return Scaffold(
          appBar: AppBar(
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
          body: AppSwitcher(
            child: state.isLoading
                ? const LoadingView(items: 6, key: ValueKey('return-form-loading'))
                : KeyedSubtree(
                    key: const ValueKey('return-form-content'),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 600),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              StaggeredEntrance(index: 0, child: _buildInfoCard(state)),
                              const SizedBox(height: 16),
                              StaggeredEntrance(index: 1, child: _buildItemsCard(context, state)),
                              const SizedBox(height: 16),
                              StaggeredEntrance(index: 2, child: _buildRefundMethodCard(context, state)),
                              const SizedBox(height: 16),
                              StaggeredEntrance(index: 3, child: _buildNotesCard(context)),
                              const SizedBox(height: 16),
                              StaggeredEntrance(index: 4, child: _buildSummaryCard(state)),
                              const SizedBox(height: 24),
                              _buildSubmitButton(context, state),
                              const SizedBox(height: 24),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildInfoCard(ReturnState state) {
    final semantic = AppSemanticColors.of(context);
    final isSale = state.returnType == ReturnType.saleReturn;
    final (accent, container) = isSale ? AppTone.info.resolveColors(context) : AppTone.warning.resolveColors(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: container,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(AppIcons.returns, color: accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.sourceInvoiceNumber != null
                        ? 'فاتورة أصلية: ${state.sourceInvoiceNumber}'
                        : 'مرتجع مباشر (بدون فاتورة)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'الطرف: ${state.partyName ?? (isSale ? 'عميل نقدي' : 'مورد عام')}',
                    style: TextStyle(color: semantic.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            StatusPill(
              label: isSale ? 'مبيعات' : 'مشتريات',
              tone: isSale ? AppTone.success : AppTone.warning,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsCard(BuildContext context, ReturnState state) {
    final semantic = AppSemanticColors.of(context);
    final cubit = context.read<ReturnCubit>();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'الأصناف المراد إرجاعها',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                Text(
                  '(${state.items.length} أصناف)',
                  style: TextStyle(color: semantic.textSecondary, fontSize: 12),
                ),
              ],
            ),
            const Divider(height: 20),
            if (state.items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: EmptyStateView(
                  icon: AppIcons.returns,
                  title: 'لا توجد أصناف في المرتجع',
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: state.items.length,
                separatorBuilder: (_, _) => const Divider(height: 24),
                itemBuilder: (context, index) {
                  final item = state.items[index];
                  final isDamaged = item.condition == ReturnCondition.damaged;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.productName,
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary),
                                ),
                                Text(
                                  'سعر الوحدة: ${item.unitPrice.formatted} • ${item.unitName}',
                                  style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            item.totalAmount.formatted,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: semantic.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // Quantity Controls
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: semantic.cardBorder),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(AppIcons.remove, size: 16),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: item.quantity.toDouble() > 1
                                      ? () {
                                          final newRaw = item.quantity.rawValue - (1 * item.quantity.scale);
                                          cubit.updateItemQuantity(
                                            index,
                                            Quantity(newRaw, scale: item.quantity.scale),
                                          );
                                        }
                                      : null,
                                ),
                                ReturnQuantityButton(
                                  quantity: item.quantity,
                                  unitName: item.unitName,
                                  onChanged: state.isSubmitting
                                      ? null
                                      : (quantity) => cubit.updateItemQuantity(index, quantity),
                                ),
                                IconButton(
                                  icon: const Icon(AppIcons.add, size: 16),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    final newRaw = item.quantity.rawValue + (1 * item.quantity.scale);
                                    cubit.updateItemQuantity(
                                      index,
                                      Quantity(newRaw, scale: item.quantity.scale),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          // Condition Chips
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ChoiceChip(
                                label: const Text('صالح لإعادة البيع', style: TextStyle(fontSize: 11)),
                                selected: !isDamaged,
                                selectedColor: semantic.successContainer,
                                onSelected: (val) {
                                  if (val) cubit.toggleItemCondition(index, ReturnCondition.resaleable);
                                },
                              ),
                              const SizedBox(width: 6),
                              ChoiceChip(
                                label: const Text('تالف / هالك', style: TextStyle(fontSize: 11)),
                                selected: isDamaged,
                                selectedColor: semantic.dangerContainer,
                                onSelected: (val) {
                                  if (val) cubit.toggleItemCondition(index, ReturnCondition.damaged);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRefundMethodCard(BuildContext context, ReturnState state) {
    final cubit = context.read<ReturnCubit>();
    final isSale = state.returnType == ReturnType.saleReturn;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: RadioGroup<RefundMethod>(
          groupValue: state.refundMethod,
          onChanged: (val) {
            if (val != null) cubit.setRefundMethod(val);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'طريقة رد وتسوية المبلغ',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 12),
              const RadioListTile<RefundMethod>(
                title: Text('رد نقدي فوري', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                subtitle: Text('خصم وصرف المبلغ من درج الكاشير أو الحساب المالي', style: TextStyle(fontSize: 11)),
                value: RefundMethod.cash,
                contentPadding: EdgeInsets.zero,
              ),
              if (state.refundMethod == RefundMethod.cash && state.moneyAccounts.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: state.selectedMoneyAccountId,
                  decoration: InputDecoration(
                    labelText: 'الخزينة المسحوب منها',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  items: state.moneyAccounts.map((acc) {
                    return DropdownMenuItem<String>(
                      value: acc.id,
                      child: Text('${acc.name} (رصيد: ${acc.currentBalance.formatted})'),
                    );
                  }).toList(),
                  onChanged: (accId) => cubit.setMoneyAccount(accId),
                ),
              ],
              const Divider(height: 16),
              RadioListTile<RefundMethod>(
                title: Text(
                  isSale ? 'تسوية بحساب العميل الآجل' : 'خصم من مستحقات المورد',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  isSale
                      ? 'تخفيض مديونية العميل أو إضافة المبلغ كرصيد دائن له'
                      : 'تخفيض ديون ومستحقات المورد لدى المنشأة',
                  style: const TextStyle(fontSize: 11),
                ),
                value: RefundMethod.customerBalance,
                contentPadding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotesCard(BuildContext context) {
    final cubit = context.read<ReturnCubit>();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'سبب الإرجاع / ملاحظات',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesController,
              decoration: InputDecoration(
                hintText: 'مثال: خطأ في المقاس، عيب صناعة، استبدال، إلخ...',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.all(12),
              ),
              maxLines: 2,
              onChanged: (val) => cubit.setNotes(val),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(ReturnState state) {
    final semantic = AppSemanticColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'إجمالي القيمة المستردة',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary),
                  ),
                  if (state.taxAmount.isPositive)
                    Text(
                      'تشمل ضريبة ${state.taxAmount.formatted}',
                      style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                    ),
                ],
              ),
            ),
            Text(
              state.totalAmount.formatted,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 20,
                color: semantic.danger,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitButton(BuildContext context, ReturnState state) {
    return SizedBox(
      height: 48,
      child: FilledButton.icon(
        icon: state.isSubmitting
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(color: Theme.of(context).colorScheme.onPrimary, strokeWidth: 2),
              )
            : const Icon(AppIcons.success),
        label: Text(
          state.isSubmitting ? 'جاري المعالجة...' : 'تأكيد وحفظ المرتجع',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: state.isSubmitting || state.items.isEmpty || _merchantId == null || _branchId == null
            ? null
            : () {
                context.read<ReturnCubit>().submitReturn(
                      merchantId: _merchantId!,
                      branchId: _branchId!,
                      requestApproval: _requestApproval,
                    );
              },
      ),
    );
  }
}
