import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity.dart';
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.errorMessage!),
              backgroundColor: AppTheme.roseDanger,
            ),
          );
        }
        if (state.isSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم حفظ ومعالجة المرتجع بنجاح'),
              backgroundColor: AppTheme.emeraldAction,
            ),
          );
          context.pop(true);
        }
      },
      builder: (context, state) {
        final isSale = state.returnType == ReturnType.saleReturn;
        final title = isSale ? 'تسجيل مرتجع مبيعات' : 'تسجيل مرتجع مشتريات (للمورد)';

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            body: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 600),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildInfoCard(state),
                            const SizedBox(height: 16),
                            _buildItemsCard(context, state),
                            const SizedBox(height: 16),
                            _buildRefundMethodCard(context, state),
                            const SizedBox(height: 16),
                            _buildNotesCard(context),
                            const SizedBox(height: 16),
                            _buildSummaryCard(state),
                            const SizedBox(height: 24),
                            _buildSubmitButton(context, state),
                            const SizedBox(height: 24),
                          ],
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
    final isSale = state.returnType == ReturnType.saleReturn;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: isSale ? const Color(0xFFE0F2FE) : const Color(0xFFFEF3C7),
              child: Icon(
                isSale ? Icons.assignment_return_rounded : Icons.keyboard_return_rounded,
                color: isSale ? const Color(0xFF0284C7) : const Color(0xFFD97706),
              ),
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
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'الطرف: ${state.partyName ?? (isSale ? 'عميل نقدي' : 'مورد عام')}',
                    style: const TextStyle(color: AppTheme.slateSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: isSale ? AppTheme.emeraldLight : AppTheme.amberLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                isSale ? 'مبيعات' : 'مشتريات',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: isSale ? AppTheme.emeraldAction : AppTheme.amberWarning,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsCard(BuildContext context, ReturnState state) {
    final cubit = context.read<ReturnCubit>();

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
                const Text(
                  'الأصناف المراد إرجاعها',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                Text(
                  '(${state.items.length} أصناف)',
                  style: const TextStyle(color: AppTheme.slateSecondary, fontSize: 12),
                ),
              ],
            ),
            const Divider(height: 20),
            if (state.items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    'لا توجد أصناف في المرتجع',
                    style: TextStyle(color: AppTheme.slateSecondary),
                  ),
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
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                Text(
                                  'سعر الوحدة: ${item.unitPrice.formatted} • ${item.unitName}',
                                  style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            item.totalAmount.formatted,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: AppTheme.emeraldAction,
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
                              border: Border.all(color: const Color(0xFFCBD5E1)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove, size: 16),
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
                                  icon: const Icon(Icons.add, size: 16),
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
                                selectedColor: AppTheme.emeraldLight,
                                onSelected: (val) {
                                  if (val) cubit.toggleItemCondition(index, ReturnCondition.resaleable);
                                },
                              ),
                              const SizedBox(width: 6),
                              ChoiceChip(
                                label: const Text('تالف / هالك', style: TextStyle(fontSize: 11)),
                                selected: isDamaged,
                                selectedColor: AppTheme.roseLight,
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
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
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
    return Card(
      elevation: 0,
      color: const Color(0xFFF8FAFC),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'إجمالي القيمة المستردة',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  if (state.taxAmount.isPositive)
                    Text(
                      'تشمل ضريبة ${state.taxAmount.formatted}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                    ),
                ],
              ),
            ),
            Text(
              state.totalAmount.formatted,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 20,
                color: AppTheme.emeraldAction,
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
      child: ElevatedButton.icon(
        icon: state.isSubmitting
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              )
            : const Icon(Icons.check_circle_outline),
        label: Text(
          state.isSubmitting ? 'جاري المعالجة...' : 'تأكيد وحفظ المرتجع',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.emeraldAction,
          foregroundColor: Colors.white,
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
