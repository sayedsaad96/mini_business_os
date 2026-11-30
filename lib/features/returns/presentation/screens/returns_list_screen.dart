import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/user_role.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/return_record.dart';
import '../../domain/repositories/return_repository.dart';
import '../cubit/returns_list_cubit.dart';
import '../cubit/returns_list_state.dart';
import '../widgets/historical_return_credit_dialog.dart';

class ReturnsListScreen extends StatelessWidget {
  const ReturnsListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ReturnsListCubit>(
      create: (_) => getIt<ReturnsListCubit>(),
      child: const _ReturnsListScreenView(),
    );
  }
}

class _ReturnsListScreenView extends StatefulWidget {
  const _ReturnsListScreenView();

  @override
  State<_ReturnsListScreenView> createState() => _ReturnsListScreenViewState();
}

class _ReturnsListScreenViewState extends State<_ReturnsListScreenView> {
  String? _merchantId;
  ReturnType? _selectedFilter;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final actRepo = getIt<ActivationRepository>();
    final merchant = await actRepo.getActiveMerchant();
    if (!mounted || merchant == null) return;

    setState(() => _merchantId = merchant.id);
    _fetchReturns();
  }

  void _fetchReturns([ReturnType? type]) {
    if (_merchantId == null) return;
    context.read<ReturnsListCubit>().loadReturns(
          merchantId: _merchantId!,
          returnType: type,
        );
  }

  void _onFilterChanged(ReturnType? type) {
    setState(() => _selectedFilter = type);
    _fetchReturns(type);
  }

  Future<void> _showReturnDetails(BuildContext context, ReturnRecord record) async {
    final returnRepo = getIt<ReturnRepository>();
    final details = await returnRepo.getReturnDetails(record.id);
    final items = details?.items ?? [];
    final auth = getIt.isRegistered<StaffAuthService>()
        ? getIt<StaffAuthService>()
        : null;
    final canReconcile =
        auth?.activeUser?.role == UserRole.owner &&
        auth?.activeSession?.merchantId == record.merchantId &&
        auth?.activeSession?.branchId == record.branchId &&
        record.returnType == ReturnType.saleReturn &&
        record.sourceInvoiceId != null;

    if (!context.mounted) return;

    final semantic = AppSemanticColors.of(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(ctx).size.height * 0.7,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'تفاصيل المرتجع #${record.returnNumber}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'التاريخ: ${DateFormat('yyyy/MM/dd - hh:mm a').format(record.createdAt)}',
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
              Text(
                'الطرف: ${record.partyName ?? (record.returnType == ReturnType.saleReturn ? 'عميل نقدي' : 'مورد عام')}',
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
              if (record.sourceInvoiceNumber != null)
                Text(
                  'رقم الفاتورة الأصلية: ${record.sourceInvoiceNumber}',
                  style: TextStyle(
                    fontSize: 12,
                    color: semantic.info,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (record.notes != null && record.notes!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'ملاحظات / سبب الإرجاع: ${record.notes}',
                    style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                  ),
                ),
              const Divider(height: 24),
              Text(
                'الأصناف المرتجعة:',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: semantic.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          'لا توجد تفاصيل أصناف',
                          style: TextStyle(color: semantic.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 12),
                        itemBuilder: (ctx, idx) {
                          final item = items[idx];
                          final isDamaged = item.condition == ReturnCondition.damaged;

                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.productName,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: semantic.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${item.quantity.toDisplayString()} ${item.unitName} × ${item.unitPrice.formatted}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: semantic.textSecondary,
                                      ),
                                    ),
                                    Container(
                                      margin: const EdgeInsets.only(top: 2),
                                      child: StatusPill(
                                        label: isDamaged ? 'تالف / هالك' : 'صالح للبيع',
                                        tone: isDamaged ? AppTone.danger : AppTone.success,
                                      ),
                                    ),
                                    if (canReconcile &&
                                        !isDamaged &&
                                        item.sourceInvoiceItemId != null)
                                      TextButton(
                                        onPressed: () async {
                                          final done = await showDialog<bool>(
                                            context: ctx,
                                            builder: (_) =>
                                                HistoricalReturnCreditDialog(
                                                  record: record,
                                                  item: item,
                                                ),
                                          );
                                          if (done == true && ctx.mounted) {
                                            showAppSnackBar(
                                              ctx,
                                              'تم تسجيل تسوية تكلفة المرتجع',
                                              type: AppSnackBarType.success,
                                            );
                                          }
                                        },
                                        child: const Text(
                                          'معاينة تسوية التكلفة',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                item.totalAmount.formatted,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: semantic.success,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'الإجمالي المسترد:',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: semantic.textPrimary,
                    ),
                  ),
                  Text(
                    record.totalAmount.formatted,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: semantic.success,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (infoAccent, infoContainer) = AppTone.info.resolveColors(context);
    final (warningAccent, warningContainer) = AppTone.warning.resolveColors(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل المرتجعات والاستبدال'),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: 'تحديث',
            onPressed: () => _fetchReturns(_selectedFilter),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(AppIcons.add),
        label: const Text('مرتجع / استبدال جديد'),
        onPressed: () {
          showModalBottomSheet(
            context: context,
            builder: (sheetCtx) {
              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: infoContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Icon(AppIcons.returns, color: infoAccent, size: 22),
                        ),
                        title: Text(
                          'تسجيل مرتجع مبيعات أو مشتريات',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'إرجاع كامل أو جزئي من فاتورة سابقة أو إرجاع مباشر',
                          style: TextStyle(color: semantic.textSecondary),
                        ),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          context.push('/returns/new').then((_) => _fetchReturns(_selectedFilter));
                        },
                      ),
                      const Divider(),
                      ListTile(
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: warningContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Icon(AppIcons.exchange, color: warningAccent, size: 22),
                        ),
                        title: Text(
                          'تسجيل عملية استبدال أصناف',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'استبدال صنف بآخر مع احتساب وتسوية الفارق المالي',
                          style: TextStyle(color: semantic.textSecondary),
                        ),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          context.push('/exchanges/new').then((_) => _fetchReturns(_selectedFilter));
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
      body: Column(
        children: [
          _buildFilterBar(),
          Expanded(
            child: BlocBuilder<ReturnsListCubit, ReturnsListState>(
              builder: (context, state) {
                Widget content;
                if (state.isLoading) {
                  content = const KeyedSubtree(
                    key: ValueKey('loading'),
                    child: LoadingView(items: 6),
                  );
                } else if (state.errorMessage != null) {
                  content = KeyedSubtree(
                    key: const ValueKey('error'),
                    child: ErrorStateView(
                      message: state.errorMessage!,
                      onRetry: () => _fetchReturns(_selectedFilter),
                    ),
                  );
                } else if (state.returns.isEmpty) {
                  content = const KeyedSubtree(
                    key: ValueKey('empty'),
                    child: EmptyStateView(
                      icon: AppIcons.returns,
                      title: 'لا توجد عمليات إرجاع أو استبدال مسجلة',
                      hint: 'يمكنك تسجيل مرتجع جديد أو بدء استبدال من خلال الزر بالأسفل',
                    ),
                  );
                } else {
                  content = KeyedSubtree(
                    key: const ValueKey('content'),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      itemCount: state.returns.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final r = state.returns[index];
                        return StaggeredEntrance(
                          index: index,
                          child: _buildReturnCard(context, r),
                        );
                      },
                    ),
                  );
                }
                return AppSwitcher(child: content);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChip(
              label: const Text('الكل'),
              selected: _selectedFilter == null,
              onSelected: (_) => _onFilterChanged(null),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: const Text('مرتجعات مبيعات'),
              selected: _selectedFilter == ReturnType.saleReturn,
              onSelected: (_) => _onFilterChanged(ReturnType.saleReturn),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: const Text('مرتجعات مشتريات'),
              selected: _selectedFilter == ReturnType.purchaseReturn,
              onSelected: (_) => _onFilterChanged(ReturnType.purchaseReturn),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReturnCard(BuildContext context, ReturnRecord record) {
    final semantic = AppSemanticColors.of(context);
    final isSale = record.returnType == ReturnType.saleReturn;
    final isExchange = record.refundMethod == RefundMethod.exchange;
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(record.createdAt);

    final AppTone badgeTone;
    final String badgeText;

    if (isExchange) {
      badgeTone = AppTone.warning;
      badgeText = 'استبدال';
    } else if (isSale) {
      badgeTone = AppTone.success;
      badgeText = 'مرتجع مبيعات';
    } else {
      badgeTone = AppTone.info;
      badgeText = 'مرتجع مشتريات';
    }

    return AppCard(
      onTap: () => _showReturnDetails(context, record),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    '#${record.returnNumber}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: semantic.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusPill(
                    label: badgeText,
                    tone: badgeTone,
                  ),
                ],
              ),
              Text(
                record.totalAmount.formatted,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: semantic.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'الطرف: ${record.partyName ?? (isSale ? 'عميل نقدي' : 'مورد عام')}',
                  style: TextStyle(fontSize: 13, color: semantic.textPrimary),
                ),
              ),
              Text(
                dateStr,
                style: TextStyle(fontSize: 11, color: semantic.textSecondary),
              ),
            ],
          ),
          if (record.sourceInvoiceNumber != null) ...[
            const SizedBox(height: 4),
            Text(
              'فاتورة أصلية: ${record.sourceInvoiceNumber}',
              style: TextStyle(fontSize: 12, color: semantic.info),
            ),
          ],
          if (record.notes != null && record.notes!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'ملاحظات: ${record.notes}',
              style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
