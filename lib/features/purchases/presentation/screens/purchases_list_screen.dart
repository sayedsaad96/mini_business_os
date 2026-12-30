import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_router.dart';
import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/purchase_invoice.dart';
import '../cubit/purchases_cubit.dart';
import '../cubit/purchases_state.dart';

class PurchasesListScreen extends StatelessWidget {
  const PurchasesListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PurchasesCubit>(
      create: (_) => getIt<PurchasesCubit>()..loadPurchases(),
      child: const _PurchasesListScreenView(),
    );
  }
}

class _PurchasesListScreenView extends StatefulWidget {
  const _PurchasesListScreenView();

  @override
  State<_PurchasesListScreenView> createState() => _PurchasesListScreenViewState();
}

class _PurchasesListScreenViewState extends State<_PurchasesListScreenView>
    with RouteAware {
  final TextEditingController _searchController = TextEditingController();
  int _selectedDateFilterIndex = 0; // 0: All, 1: Today, 2: This Week, 3: This Month
  ModalRoute<void>? _subscribedRoute;
  bool _reloadingFromPush = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final isEscape = event.logicalKey == LogicalKeyboardKey.escape;
    final isAltLeft =
        event.logicalKey == LogicalKeyboardKey.arrowLeft &&
        HardwareKeyboard.instance.isAltPressed;
    if (!isEscape && !isAltLeft) return false;
    _goBackOrHome(context);
    return true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      if (route != null) {
        appRouteObserver.subscribe(this, route);
      }
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didPopNext() {
    if (!_reloadingFromPush && mounted) {
      context.read<PurchasesCubit>().loadPurchases();
    }
  }

  void _goBackOrHome(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  Future<void> _pushAndReload(BuildContext context, String location) async {
    _reloadingFromPush = true;
    try {
      await context.push(location);
      if (context.mounted) {
        await context.read<PurchasesCubit>().loadPurchases();
      }
    } finally {
      _reloadingFromPush = false;
    }
  }

  void _applyDateFilter(int index) {
    setState(() => _selectedDateFilterIndex = index);
    final now = DateTime.now();
    DateTime? from;
    DateTime? to;

    if (index == 1) {
      from = DateTime(now.year, now.month, now.day);
      to = DateTime(now.year, now.month, now.day, 23, 59, 59);
    } else if (index == 2) {
      final startOfWeek = now.subtract(Duration(days: now.weekday % 7));
      from = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
      to = now;
    } else if (index == 3) {
      from = DateTime(now.year, now.month, 1);
      to = now;
    }

    context.read<PurchasesCubit>().setDateFilter(fromDate: from, toDate: to);
  }

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(
        leading: canPop
            ? null
            : IconButton(
                key: const Key('purchases-return-home-button'),
                tooltip: context.l10n.backToHome,
                icon: const Icon(AppIcons.home),
                onPressed: () => context.go('/home'),
              ),
        title: AppBarTitle(
          icon: AppIcons.purchases,
          title: context.tr(
            'سجل فواتير المشتريات والتوريدات',
            'Purchase Invoices & Supplies',
          ),
          tone: AppTone.info,
        ),
        actions: [
          if (canPop)
            IconButton(
              key: const Key('purchases-home-action'),
              tooltip: context.l10n.backToHome,
              icon: const Icon(AppIcons.home),
              onPressed: () => context.go('/home'),
            ),
          IconButton(
            tooltip: context.tr('تحديث', 'Refresh'),
            icon: const Icon(AppIcons.refresh),
            onPressed: () => context.read<PurchasesCubit>().loadPurchases(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(AppIcons.cart),
        label: Text(
          context.tr('فاتورة مشتريات جديدة', 'New Purchase Invoice'),
        ),
        onPressed: () => _pushAndReload(context, '/purchases/new'),
      ),
      body: PageContainer(
        maxWidth: 1080,
        child: BlocBuilder<PurchasesCubit, PurchasesState>(
          builder: (context, state) {
            Widget content;
            if (state.status == PurchasesStatus.loading &&
                state.purchases.isEmpty) {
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
      ),
    );
  }

  Widget _buildContent(BuildContext context, PurchasesState state) {
    final semantic = AppSemanticColors.of(context);
    final currency = state.purchases.isEmpty
        ? Currency.egp
        : state.purchases.first.totalAmount.currency;
    final totalPurchases = state.purchases.fold(
      Money.zero(currency: currency),
      (sum, p) => sum + p.totalAmount,
    );
    final totalPaid = state.purchases.fold(
      Money.zero(currency: currency),
      (sum, p) => sum + p.paidAmount,
    );
    final totalRemaining = state.purchases.fold(
      Money.zero(currency: currency),
      (sum, p) => sum + p.remainingAmount,
    );

    return Column(
      children: [
        // Top Search and Date Filter
        Padding(
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
          child: Column(
            children: [
              SearchField(
                controller: _searchController,
                hintText: context.tr('بحث برقم الفاتورة أو اسم المورد...', 'Search by invoice number or supplier...'),
                onChanged: (q) => context.read<PurchasesCubit>().search(q),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip(context.tr('الكل', 'All'), 0),
                    const SizedBox(width: 8),
                    _buildFilterChip(context.tr('اليوم', 'Today'), 1),
                    const SizedBox(width: 8),
                    _buildFilterChip(context.tr('هذا الأسبوع', 'This Week'), 2),
                    const SizedBox(width: 8),
                    _buildFilterChip(context.tr('هذا الشهر', 'This Month'), 3),
                  ],
                ),
              ),
            ],
          ),
        ),

        // KPI Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  context,
                  context.tr('إجمالي المشتريات', 'Total Purchases'),
                  context.formatMoney(totalPurchases),
                  semantic.info,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricCard(
                  context,
                  context.tr('المسدد نقداً', 'Paid'),
                  context.formatMoney(totalPaid),
                  semantic.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricCard(
                  context,
                  context.tr('آجل للموردين', 'Supplier Dues'),
                  context.formatMoney(totalRemaining),
                  semantic.danger,
                ),
              ),
            ],
          ),
        ),

        // Invoices List
        Expanded(
          child: state.purchases.isEmpty
              ? EmptyStateView(
                  icon: AppIcons.purchases,
                  title: context.tr('لا توجد فواتير مشتريات مسجلة', 'No purchase invoices recorded'),
                  hint: context.tr(
                    'سجّل أول فاتورة توريد لمتابعة المشتريات ومستحقات الموردين',
                    'Record your first supply invoice to track purchases and supplier dues',
                  ),
                  action: FilledButton.icon(
                    icon: const Icon(AppIcons.cart),
                    label: Text(context.tr('تسجيل أول فاتورة مشتريات', 'Record First Purchase Invoice')),
                    onPressed: () => _pushAndReload(context, '/purchases/new'),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  itemCount: state.purchases.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final purchase = state.purchases[index];
                    return StaggeredEntrance(
                      index: index,
                      child: _buildPurchaseCard(context, purchase),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String label, int index) {
    final isSelected = _selectedDateFilterIndex == index;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => _applyDateFilter(index),
    );
  }

  Widget _buildMetricCard(BuildContext context, String label, String value, Color accent) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: semantic.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                fontFeatures: AppTypography.tabularFigures,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPurchaseCard(BuildContext context, PurchaseInvoice purchase) {
    final semantic = AppSemanticColors.of(context);
    final statusTone = switch (purchase.paymentStatus) {
      PurchasePaymentStatus.paid => AppTone.success,
      PurchasePaymentStatus.partiallyPaid => AppTone.warning,
      PurchasePaymentStatus.unpaid => AppTone.danger,
      PurchasePaymentStatus.settledByReturn => AppTone.info,
    };

    final dateStr = context.l10n.formatDateTime(purchase.createdAt);

    return AppCard(
      onTap: () => _pushAndReload(context, '/purchases/${purchase.id}'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Tooltip(
                        message: purchase.invoiceNumber,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: semantic.infoContainer,
                            borderRadius: AppRadius.pill,
                          ),
                          child: Text(
                            purchase.displayReference,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: semantic.info,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (purchase.supplierInvoiceNumber != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '(${purchase.supplierInvoiceNumber})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: purchase.paymentStatus.localizedName(context.isEnglish),
                tone: statusTone,
                showDot: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(AppIcons.purchases, size: 16, color: semantic.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  purchase.supplierName ?? context.tr('مورد غير محدد', 'Unspecified Supplier'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: semantic.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                context.formatMoney(purchase.totalAmount),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  fontFeatures: AppTypography.tabularFigures,
                  color: semantic.info,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(dateStr, style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
              if (purchase.remainingAmount.isPositive)
                Text(
                  context.tr(
                    'متبقي: ${context.formatMoney(purchase.remainingAmount)}',
                    'Due: ${context.formatMoney(purchase.remainingAmount)}',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTypography.tabularFigures,
                    color: semantic.danger,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
