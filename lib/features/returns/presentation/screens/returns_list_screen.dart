import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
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
        final strings = ctx.l10n;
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
                      strings.tr(
                        'تفاصيل المرتجع #${record.returnNumber}',
                        'Return Details #${record.returnNumber}',
                      ),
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
                strings.tr(
                  'التاريخ: ${strings.formatDateTime(record.createdAt)}',
                  'Date: ${strings.formatDateTime(record.createdAt)}',
                ),
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
              Text(
                strings.tr(
                  'الطرف: ${record.partyName ?? (record.returnType == ReturnType.saleReturn ? 'عميل نقدي' : 'مورد عام')}',
                  'Party: ${record.partyName ?? (record.returnType == ReturnType.saleReturn ? 'Walk-in Customer' : 'General Supplier')}',
                ),
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
              if (record.sourceInvoiceNumber != null)
                Text(
                  strings.tr(
                    'رقم الفاتورة الأصلية: ${record.sourceInvoiceNumber}',
                    'Original Invoice #: ${record.sourceInvoiceNumber}',
                  ),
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
                    strings.tr(
                      'ملاحظات / سبب الإرجاع: ${record.notes}',
                      'Notes / Return Reason: ${record.notes}',
                    ),
                    style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                  ),
                ),
              const Divider(height: 24),
              Text(
                strings.tr('الأصناف المرتجعة:', 'Returned Items:'),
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
                          strings.tr(
                            'لا توجد تفاصيل أصناف',
                            'No item details available',
                          ),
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
                                      '${item.quantity.toDisplayString()} ${item.unitName} × ${strings.formatMoney(item.unitPrice)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: semantic.textSecondary,
                                      ),
                                    ),
                                    Container(
                                      margin: const EdgeInsets.only(top: 2),
                                      child: StatusPill(
                                        label: item.condition.localizedName(strings.isEnglish),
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
                                              strings.tr(
                                                'تم تسجيل تسوية تكلفة المرتجع',
                                                'Return cost reconciliation recorded',
                                              ),
                                              type: AppSnackBarType.success,
                                            );
                                          }
                                        },
                                        child: Text(
                                          strings.tr(
                                            'معاينة تسوية التكلفة',
                                            'Preview Cost Reconciliation',
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                strings.formatMoney(item.totalAmount),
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
                    strings.tr('الإجمالي المسترد:', 'Total Refunded:'),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: semantic.textPrimary,
                    ),
                  ),
                  Text(
                    strings.formatMoney(record.totalAmount),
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
        title: AppBarTitle(
          icon: AppIcons.returns,
          title: context.tr(
            'سجل المرتجعات والاستبدال',
            'Returns & Exchanges Log',
          ),
          tone: AppTone.danger,
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث', 'Refresh'),
            onPressed: () => _fetchReturns(_selectedFilter),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(AppIcons.add),
        label: Text(
          context.tr('مرتجع / استبدال جديد', 'New Return / Exchange'),
        ),
        onPressed: () {
          showModalBottomSheet(
            context: context,
            builder: (sheetCtx) {
              final strings = sheetCtx.l10n;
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
                          strings.tr(
                            'تسجيل مرتجع مبيعات أو مشتريات',
                            'Record Sale or Purchase Return',
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          strings.tr(
                            'إرجاع كامل أو جزئي من فاتورة سابقة أو إرجاع مباشر',
                            'Full or partial return from an invoice or direct return',
                          ),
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
                          strings.tr(
                            'تسجيل عملية استبدال أصناف',
                            'Record Item Exchange',
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          strings.tr(
                            'استبدال صنف بآخر مع احتساب وتسوية الفارق المالي',
                            'Swap items and calculate and settle the difference',
                          ),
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
      body: PageContainer(
        maxWidth: 1040,
        child: Column(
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
                    content = KeyedSubtree(
                      key: const ValueKey('empty'),
                      child: EmptyStateView(
                        icon: AppIcons.returns,
                        title: context.tr(
                          'لا توجد عمليات إرجاع أو استبدال مسجلة',
                          'No returns or exchanges recorded',
                        ),
                        hint: context.tr(
                          'يمكنك تسجيل مرتجع جديد أو بدء استبدال من خلال الزر بالأسفل',
                          'Use the button below to record a return or start an exchange',
                        ),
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
              label: Text(context.tr('الكل', 'All')),
              selected: _selectedFilter == null,
              onSelected: (_) => _onFilterChanged(null),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: Text(context.tr('مرتجعات مبيعات', 'Sales Returns')),
              selected: _selectedFilter == ReturnType.saleReturn,
              onSelected: (_) => _onFilterChanged(ReturnType.saleReturn),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: Text(context.tr('مرتجعات مشتريات', 'Purchase Returns')),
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
    final dateStr = context.l10n.formatDateTime(record.createdAt);

    final AppTone badgeTone;
    final String badgeText;

    if (isExchange) {
      badgeTone = AppTone.warning;
      badgeText = context.tr('استبدال', 'Exchange');
    } else if (isSale) {
      badgeTone = AppTone.success;
      badgeText = ReturnType.saleReturn.localizedName(context.isEnglish);
    } else {
      badgeTone = AppTone.info;
      badgeText = ReturnType.purchaseReturn.localizedName(context.isEnglish);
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
                    showDot: true,
                  ),
                ],
              ),
              Text(
                context.formatMoney(record.totalAmount),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  fontFeatures: AppTypography.tabularFigures,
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
                  context.tr(
                    'الطرف: ${record.partyName ?? (isSale ? 'عميل نقدي' : 'مورد عام')}',
                    'Party: ${record.partyName ?? (isSale ? 'Walk-in Customer' : 'General Supplier')}',
                  ),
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
              context.tr(
                'فاتورة أصلية: ${record.sourceInvoiceNumber}',
                'Original Invoice: ${record.sourceInvoiceNumber}',
              ),
              style: TextStyle(fontSize: 12, color: semantic.info),
            ),
          ],
          if (record.notes != null && record.notes!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              context.tr(
                'ملاحظات: ${record.notes}',
                'Notes: ${record.notes}',
              ),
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
