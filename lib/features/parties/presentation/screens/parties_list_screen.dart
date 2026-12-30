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
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/section_header.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/supplier.dart';
import '../../domain/repositories/party_repository.dart';
import '../cubit/parties_cubit.dart';
import '../cubit/parties_state.dart';
import 'cheques_screen.dart';
import 'dialogs/money_account_dialog.dart';
import 'dialogs/payment_collection_dialog.dart';
import 'dialogs/money_transfer_dialog.dart';

class PartiesListScreen extends StatelessWidget {
  const PartiesListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(create: (context) => getIt<PartiesCubit>(), child: const _PartiesListView());
  }
}

class _PartiesListView extends StatefulWidget {
  const _PartiesListView();

  @override
  State<_PartiesListView> createState() => _PartiesListViewState();
}

class _PartiesListViewState extends State<_PartiesListView> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _searchController = TextEditingController();
  String? _merchantId;
  String? _branchId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        context.read<PartiesCubit>().switchTab(_tabController.index);
      }
    });
    _initData();
  }

  Future<void> _initData() async {
    final activationRepo = getIt<ActivationRepository>();
    final device = await activationRepo.getActiveDevice();
    if (!mounted) return;
    setState(() {
      _merchantId = device?.merchantId;
      _branchId = device?.branchId;
    });

    if (mounted) {
      context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _openPaymentDialog({
    Customer? customer,
    Supplier? supplier,
    required List<MoneyAccount> accounts,
  }) async {
    final cubit = context.read<PartiesCubit>();
    await showDialog<bool>(
      context: context,
      builder: (context) {
        return BlocProvider.value(
          value: cubit,
          child: PaymentCollectionDialog(
            customer: customer,
            supplier: supplier,
            moneyAccounts: accounts,
            merchantId: _merchantId!,
            branchId: _branchId!,
          ),
        );
      },
    );
  }

  Future<void> _openMoneyAccountDialog({MoneyAccount? initial}) async {
    if (_merchantId == null || _branchId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => MoneyAccountDialog(
        merchantId: _merchantId!,
        branchId: _branchId!,
        partyRepository: getIt<PartyRepository>(),
        initial: initial,
      ),
    );
    if (saved == true && mounted) {
      context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId, activeTab: 2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final addAction = BlocBuilder<PartiesCubit, PartiesState>(
      builder: (context, state) {
        if (state is! PartiesLoaded) return const SizedBox.shrink();

        if (_tabController.index == 0) {
          return FloatingActionButton.extended(
            onPressed: () async {
              await context.push('/parties/customers/new');
              if (context.mounted) {
                context.read<PartiesCubit>().loadParties(
                  merchantId: _merchantId,
                  branchId: _branchId,
                  activeTab: 0,
                );
              }
            },
            icon: const Icon(AppIcons.person),
            label: Text(strings.tr('إضافة عميل جديد', 'Add New Customer')),
          );
        } else if (_tabController.index == 1) {
          return FloatingActionButton.extended(
            onPressed: () async {
              await context.push('/parties/suppliers/new');
              if (context.mounted) {
                context.read<PartiesCubit>().loadParties(
                  merchantId: _merchantId,
                  branchId: _branchId,
                  activeTab: 1,
                );
              }
            },
            icon: const Icon(AppIcons.suppliers),
            label: Text(strings.tr('إضافة مورد جديد', 'Add New Supplier')),
          );
        } else if (_tabController.index == 2) {
          return FloatingActionButton.extended(
            key: const Key('parties-add-account-fab'),
            onPressed: _merchantId == null || _branchId == null ? null : () => _openMoneyAccountDialog(),
            icon: const Icon(AppIcons.add),
            label: Text(strings.tr('إضافة خزينة / حساب', 'Add Account')),
          );
        }
        return const SizedBox.shrink();
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.customers,
          title: strings.tr('العملاء والموردين والحسابات', 'Parties & Accounts'),
          tone: AppTone.warning,
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.cheques),
            tooltip: strings.tr('الشيكات', 'Cheques'),
            onPressed: _merchantId == null || _branchId == null
                ? null
                : () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChequesScreen(merchantId: _merchantId!, branchId: _branchId!),
                      ),
                    );
                    if (context.mounted) {
                      context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
                    }
                  },
          ),
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: strings.tr('تحديث البيانات', 'Refresh Data'),
            onPressed: () =>
                context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(icon: const Icon(AppIcons.customers, size: 20), text: strings.tr('العملاء', 'Customers')),
            Tab(icon: const Icon(AppIcons.purchases, size: 20), text: strings.tr('الموردين', 'Suppliers')),
            Tab(
              icon: const Icon(AppIcons.wallet, size: 20),
              text: strings.tr('الخزائن والحسابات', 'Cash & Bank Accounts'),
            ),
          ],
        ),
      ),
      floatingActionButton: compact ? null : addAction,
      bottomNavigationBar: compact && MediaQuery.viewInsetsOf(context).bottom == 0
          ? SafeArea(
              top: false,
              minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: addAction,
            )
          : null,
      body: BlocBuilder<PartiesCubit, PartiesState>(
        builder: (context, state) {
          Widget content;
          if (state is PartiesLoading) {
            content = const KeyedSubtree(key: ValueKey('loading'), child: LoadingView(items: 6));
          } else if (state is PartiesError) {
            content = KeyedSubtree(
              key: const ValueKey('error'),
              child: ErrorStateView(
                message: state.message,
                onRetry: () =>
                    context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId),
              ),
            );
          } else if (state is PartiesLoaded) {
            content = KeyedSubtree(
              key: const ValueKey('content'),
              child: PageContainer(
                maxWidth: 1080,
                child: NestedScrollView(
                  headerSliverBuilder: (context, _) => [
                    SliverToBoxAdapter(child: _buildKpiMetricsHeader(state)),
                    SliverToBoxAdapter(child: _buildSearchAndFilterBar(state)),
                  ],
                  body: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildCustomersTab(state),
                      _buildSuppliersTab(state),
                      _buildMoneyAccountsTab(state),
                    ],
                  ),
                ),
              ),
            );
          } else {
            content = const SizedBox.shrink();
          }
          return AppSwitcher(child: content);
        },
      ),
    );
  }

  Widget _buildKpiMetricsHeader(PartiesLoaded state) {
    final strings = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 500;
          return AdaptiveFormRow(
            children: [
              KpiCard(
                label: strings.tr('إجمالي الآجل عند العملاء', 'Total Receivables'),
                value: strings.formatMoney(state.totalReceivables),
                icon: compact ? null : AppIcons.moneyIn,
                accentTone: AppTone.danger,
                compact: compact,
              ),

              KpiCard(
                label: strings.tr('إجمالي مديونيات الموردين', 'Total Payables'),
                value: strings.formatMoney(state.totalPayables),
                icon: compact ? null : AppIcons.moneyOut,
                accentTone: AppTone.warning,
                compact: compact,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSearchAndFilterBar(PartiesLoaded state) {
    final strings = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
      child: AdaptiveFormRow(
        minFieldWidth: 245,
        children: [
          SearchField(
            controller: _searchController,
            hintText: strings.tr('الاسم أو رقم الهاتف', 'Name or phone'),
            onChanged: (val) => context.read<PartiesCubit>().search(val, merchantId: _merchantId),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilterChip(
              label: Text(strings.tr('عليهم مبالغ / مستحق فقط', 'With balance / due only')),
              selected: state.filterOnlyWithBalance,
              onSelected: (val) =>
                  context.read<PartiesCubit>().toggleBalanceFilter(val, merchantId: _merchantId),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomersTab(PartiesLoaded state) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    if (state.customers.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.customers,
        title: strings.tr('لا يوجد عملاء مسجلين', 'No customers registered'),
        hint: strings.tr(
          'أضف أول عميل لبدء تسجيل المبيعات الآجلة والتحصيلات',
          'Add your first customer to start tracking credit sales and collections',
        ),
        action: FilledButton.icon(
          onPressed: () async {
            await context.push('/parties/customers/new');
            if (mounted) {
              context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
            }
          },
          icon: const Icon(AppIcons.add),
          label: Text(strings.tr('إضافة عميل جديد', 'Add New Customer')),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 88),
      itemCount: state.customers.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final c = state.customers[index];
        final Color balanceColor = c.isDebtor
            ? semantic.danger
            : (c.isCreditor ? semantic.success : semantic.textSecondary);

        return StaggeredEntrance(
          index: index,
          child: AppCard(
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: semantic.successContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(AppIcons.person, color: semantic.success, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AdaptiveDetails(
                    details: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (c.branchId == null)
                          Text(
                            strings.tr('غير معين لفرع — للعرض فقط', 'Unassigned branch — read-only'),
                            style: TextStyle(fontSize: 11.5, color: semantic.textSecondary),
                          ),
                        Text(
                          c.name,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: semantic.textPrimary,
                          ),
                        ),
                        if (c.phone != null && c.phone!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(c.phone!, style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                        ],
                        if (c.creditLimit != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            strings.tr(
                              'سقف الائتمان: ${strings.formatMoney(c.creditLimit!)}',
                              'Credit Limit: ${strings.formatMoney(c.creditLimit!)}',
                            ),
                            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                          ),
                        ],
                      ],
                    ),
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          strings.formatMoney(c.currentBalance),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            fontFeatures: AppTypography.tabularFigures,
                            color: balanceColor,
                          ),
                        ),
                        Text(
                          c.isDebtor
                              ? strings.tr('مستحق عليه', 'Amount Due')
                              : (c.isCreditor
                                    ? strings.tr('له رصيد', 'Credit Balance')
                                    : strings.tr('خالص', 'Settled')),
                          style: TextStyle(fontSize: 11, color: balanceColor, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (c.branchId != null && !c.isWalkIn)
                  PopupMenuButton<String>(
                    onSelected: (val) async {
                      if (val == 'collect') {
                        _openPaymentDialog(customer: c, accounts: state.moneyAccounts);
                      } else if (val == 'details') {
                        context.push('/parties/details/customer/${c.id}');
                      } else if (val == 'edit') {
                        await context.push('/parties/customers/${c.id}/edit');
                        if (mounted && context.mounted) {
                          context.read<PartiesCubit>().loadParties(
                            merchantId: _merchantId,
                            branchId: _branchId,
                            activeTab: 0,
                          );
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'collect',
                        child: Row(
                          children: [
                            Icon(AppIcons.moneyIn, size: 18, color: semantic.success),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.tr('سجل قبض / تحصيل', 'Record Receipt / Collection'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(AppIcons.edit, size: 18, color: semantic.textPrimary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.tr('تعديل البيانات', 'Edit Details'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'details',
                        child: Row(
                          children: [
                            Icon(AppIcons.sales, size: 18, color: semantic.textPrimary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.tr('كشف الحساب والذاكرة', 'Statement & History'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSuppliersTab(PartiesLoaded state) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    if (state.suppliers.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.suppliers,
        title: strings.tr('لا يوجد موردين مسجلين', 'No suppliers registered'),
        hint: strings.tr(
          'أضف أول مورد لبدء تسجيل فواتير التوريد والسداد',
          'Add your first supplier to start tracking purchase invoices and payments',
        ),
        action: FilledButton.icon(
          onPressed: () async {
            await context.push('/parties/suppliers/new');
            if (mounted) {
              context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
            }
          },
          icon: const Icon(AppIcons.add),
          label: Text(strings.tr('إضافة مورد جديد', 'Add New Supplier')),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 88),
      itemCount: state.suppliers.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final s = state.suppliers[index];
        final Color balanceColor = s.hasPayable
            ? semantic.warning
            : (s.hasAdvanceCredit ? semantic.success : semantic.textSecondary);

        return StaggeredEntrance(
          index: index,
          child: AppCard(
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: semantic.warningContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(AppIcons.store, color: semantic.warning, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AdaptiveDetails(
                    details: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (s.branchId == null)
                          Text(
                            strings.tr('غير معين لفرع — للعرض فقط', 'Unassigned branch — read-only'),
                            style: TextStyle(fontSize: 11.5, color: semantic.textSecondary),
                          ),
                        Text(
                          s.name,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: semantic.textPrimary,
                          ),
                        ),
                        if (s.contactPerson != null && s.contactPerson!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            strings.tr('مسؤول التواصل: ${s.contactPerson}', 'Contact: ${s.contactPerson}'),
                            style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                          ),
                        ],
                        if (s.phone != null && s.phone!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(s.phone!, style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                        ],
                      ],
                    ),
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          strings.formatMoney(s.currentBalance),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            fontFeatures: AppTypography.tabularFigures,
                            color: balanceColor,
                          ),
                        ),
                        Text(
                          s.hasPayable
                              ? strings.tr('مستحق له علينا', 'Payable')
                              : (s.hasAdvanceCredit
                                    ? strings.tr('رصيد مقدم لنا', 'Advance Credit')
                                    : strings.tr('خالص', 'Settled')),
                          style: TextStyle(fontSize: 11, color: balanceColor, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (s.branchId != null)
                  PopupMenuButton<String>(
                    onSelected: (val) async {
                      if (val == 'pay') {
                        _openPaymentDialog(supplier: s, accounts: state.moneyAccounts);
                      } else if (val == 'details') {
                        context.push('/parties/details/supplier/${s.id}');
                      } else if (val == 'edit') {
                        await context.push('/parties/suppliers/${s.id}/edit');
                        if (mounted && context.mounted) {
                          context.read<PartiesCubit>().loadParties(
                            merchantId: _merchantId,
                            branchId: _branchId,
                            activeTab: 1,
                          );
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'pay',
                        child: Row(
                          children: [
                            Icon(AppIcons.moneyOut, size: 18, color: semantic.warning),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.tr('سجل سداد / دفع', 'Record Payment'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(AppIcons.edit, size: 18, color: semantic.textPrimary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.tr('تعديل البيانات', 'Edit Details'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'details',
                        child: Row(
                          children: [
                            Icon(AppIcons.sales, size: 18, color: semantic.textPrimary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.tr('كشف الحساب وسجل السداد', 'Statement & Payment Log'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMoneyAccountsTab(PartiesLoaded state) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final branchAccounts = state.moneyAccounts.length;
    final unassigned = state.unassignedMoneyAccounts;
    return CustomScrollView(
      slivers: [
        if (state.moneyAccounts.length >= 2)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 0),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final success = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => MoneyTransferDialog(
                        moneyAccounts: state.moneyAccounts,
                        merchantId: _merchantId!,
                        branchId: _branchId!,
                        partyRepository: getIt<PartyRepository>(),
                      ),
                    );
                    if (success == true && mounted) {
                      context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
                    }
                  },
                  icon: const Icon(AppIcons.exchange),
                  label: Text(strings.tr('تحويل نقدية بين الخزائن والحسابات', 'Transfer Between Accounts')),
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 88),
          sliver: SliverList.separated(
            itemCount: branchAccounts + (unassigned.isEmpty ? 0 : unassigned.length + 1),
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              if (index >= branchAccounts) {
                if (index == branchAccounts) {
                  return Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: SectionHeader(
                      title: strings.tr(
                        'حسابات قديمة تحتاج مراجعة الفرع',
                        'Legacy accounts requiring branch review',
                      ),
                    ),
                  );
                }
                final account = unassigned[index - branchAccounts - 1];
                return StaggeredEntrance(
                  index: index,
                  child: AppCard(
                    child: ListTile(
                      leading: Icon(AppIcons.history, color: semantic.textFaint),
                      title: Text(
                        account.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: semantic.textPrimary,
                        ),
                      ),
                      trailing: Text(
                        strings.formatMoney(account.currentBalance),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          fontFeatures: AppTypography.tabularFigures,
                          color: semantic.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }
              final acc = state.moneyAccounts[index];

              return StaggeredEntrance(
                index: index,
                child: AppCard(
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: semantic.innerTile,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Icon(
                          acc.type == MoneyAccountType.cash
                              ? AppIcons.pointOfSale
                              : (acc.type == MoneyAccountType.wallet
                                    ? AppIcons.smartphone
                                    : AppIcons.treasury),
                          color: semantic.textPrimary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: AdaptiveDetails(
                          details: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    acc.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: semantic.textPrimary,
                                    ),
                                  ),
                                  if (acc.isDefault)
                                    StatusPill(
                                      label: strings.tr('الافتراضي', 'Default'),
                                      tone: AppTone.success,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                acc.type.localizedName(strings.isEnglish),
                                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                              ),
                            ],
                          ),
                          trailing: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                strings.formatMoney(acc.currentBalance),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  fontFeatures: AppTypography.tabularFigures,
                                  color: semantic.success,
                                ),
                              ),
                              Text(
                                strings.tr('الرصيد المتاح', 'Available Balance'),
                                style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: ValueKey('edit-money-account-${acc.id}'),
                        icon: const Icon(AppIcons.edit, size: 20),
                        tooltip: strings.tr('تعديل الحساب', 'Edit Account'),
                        onPressed: () => _openMoneyAccountDialog(initial: acc),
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
  }
}
