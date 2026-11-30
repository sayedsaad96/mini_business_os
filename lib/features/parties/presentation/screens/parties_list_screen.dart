import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/loading_view.dart';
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
import 'dialogs/payment_collection_dialog.dart';
import 'dialogs/money_transfer_dialog.dart';

class PartiesListScreen extends StatelessWidget {
  const PartiesListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<PartiesCubit>(),
      child: const _PartiesListView(),
    );
  }
}

class _PartiesListView extends StatefulWidget {
  const _PartiesListView();

  @override
  State<_PartiesListView> createState() => _PartiesListViewState();
}

class _PartiesListViewState extends State<_PartiesListView>
    with SingleTickerProviderStateMixin {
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

  void _openPaymentDialog({Customer? customer, Supplier? supplier, required List<MoneyAccount> accounts}) async {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('العملاء والموردين والحسابات (Parties & Accounts)'),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.cheques),
            tooltip: 'الشيكات',
            onPressed: _merchantId == null || _branchId == null ? null : () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => ChequesScreen(merchantId: _merchantId!, branchId: _branchId!),
              ));
              if (context.mounted) {
                context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
              }
            },
          ),
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: 'تحديث البيانات',
            onPressed: () => context.read<PartiesCubit>().loadParties(
                  merchantId: _merchantId,
                  branchId: _branchId,
                ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(AppIcons.customers, size: 20), text: 'العملاء (Customers)'),
            Tab(icon: Icon(AppIcons.purchases, size: 20), text: 'الموردين (Suppliers)'),
            Tab(icon: Icon(AppIcons.wallet, size: 20), text: 'الخزائن والحسابات'),
          ],
        ),
      ),
      floatingActionButton: BlocBuilder<PartiesCubit, PartiesState>(
        builder: (context, state) {
          if (state is! PartiesLoaded) return const SizedBox.shrink();

          if (_tabController.index == 0) {
            return FloatingActionButton.extended(
              onPressed: () async {
                await context.push('/parties/customers/new');
                if (context.mounted) {
                  context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
                }
              },
              icon: const Icon(AppIcons.person),
              label: const Text('إضافة عميل جديد'),
            );
          } else if (_tabController.index == 1) {
            return FloatingActionButton.extended(
              onPressed: () async {
                await context.push('/parties/suppliers/new');
                if (context.mounted) {
                  context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
                }
              },
              icon: const Icon(AppIcons.suppliers),
              label: const Text('إضافة مورد جديد'),
            );
          }
          return const SizedBox.shrink();
        },
      ),
      body: BlocBuilder<PartiesCubit, PartiesState>(
        builder: (context, state) {
          Widget content;
          if (state is PartiesLoading) {
            content = const KeyedSubtree(
              key: ValueKey('loading'),
              child: LoadingView(items: 6),
            );
          } else if (state is PartiesError) {
            content = KeyedSubtree(
              key: const ValueKey('error'),
              child: ErrorStateView(
                message: state.message,
                onRetry: () => context.read<PartiesCubit>().loadParties(
                      merchantId: _merchantId,
                      branchId: _branchId,
                    ),
              ),
            );
          } else if (state is PartiesLoaded) {
            content = KeyedSubtree(
              key: const ValueKey('content'),
              child: Column(
                children: [
                  _buildKpiMetricsHeader(state),
                  _buildSearchAndFilterBar(state),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildCustomersTab(state),
                        _buildSuppliersTab(state),
                        _buildMoneyAccountsTab(state),
                      ],
                    ),
                  ),
                ],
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: KpiCard(
              label: 'إجمالي الآجل عند العملاء (Receivables)',
              value: state.totalReceivables.formatArabic(),
              icon: AppIcons.moneyIn,
              accentTone: AppTone.danger,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: KpiCard(
              label: 'إجمالي مديونيات الموردين (Payables)',
              value: state.totalPayables.formatArabic(),
              icon: AppIcons.moneyOut,
              accentTone: AppTone.warning,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterBar(PartiesLoaded state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
      child: Row(
        children: [
          Expanded(
            child: SearchField(
              controller: _searchController,
              hintText: 'ابحث بالاسم أو رقم الهاتف...',
              onChanged: (val) => context.read<PartiesCubit>().search(val, merchantId: _merchantId),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          FilterChip(
            label: const Text('عليهم مبالغ / مستحق فقط'),
            selected: state.filterOnlyWithBalance,
            onSelected: (val) =>
                context.read<PartiesCubit>().toggleBalanceFilter(val, merchantId: _merchantId),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomersTab(PartiesLoaded state) {
    final semantic = AppSemanticColors.of(context);
    if (state.customers.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.customers,
        title: 'لا يوجد عملاء مسجلين',
        hint: 'أضف أول عميل لبدء تسجيل المبيعات الآجلة والتحصيلات',
        action: FilledButton.icon(
          onPressed: () async {
            await context.push('/parties/customers/new');
            if (mounted) context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
          },
          icon: const Icon(AppIcons.add),
          label: const Text('إضافة عميل جديد'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (c.branchId == null)
                        Text(
                          'غير معين لفرع — للعرض فقط',
                          style: TextStyle(fontSize: 11, color: semantic.textFaint),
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
                          'سقف الائتمان: ${c.creditLimit!.formatArabic()}',
                          style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      c.currentBalance.formatArabic(),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: balanceColor),
                    ),
                    Text(
                      c.isDebtor ? 'مستحق عليه' : (c.isCreditor ? 'له رصيد' : 'خالص'),
                      style: TextStyle(fontSize: 11, color: balanceColor, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                if (c.branchId != null && !c.isWalkIn)
                  PopupMenuButton<String>(
                  onSelected: (val) {
                    if (val == 'collect') {
                      _openPaymentDialog(customer: c, accounts: state.moneyAccounts);
                    } else if (val == 'details') {
                      context.push('/parties/details/customer/${c.id}');
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'collect',
                      child: Row(
                        children: [
                          Icon(AppIcons.moneyIn, size: 18, color: semantic.success),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('سجل قبض / تحصيل', overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'details',
                      child: Row(
                        children: [
                          Icon(AppIcons.sales, size: 18, color: semantic.textPrimary),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('كشف الحساب والذاكرة', overflow: TextOverflow.ellipsis)),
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
    if (state.suppliers.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.suppliers,
        title: 'لا يوجد موردين مسجلين',
        hint: 'أضف أول مورد لبدء تسجيل فواتير التوريد والسداد',
        action: FilledButton.icon(
          onPressed: () async {
            await context.push('/parties/suppliers/new');
            if (mounted) context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
          },
          icon: const Icon(AppIcons.add),
          label: const Text('إضافة مورد جديد'),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (s.branchId == null)
                        Text(
                          'غير معين لفرع — للعرض فقط',
                          style: TextStyle(fontSize: 11, color: semantic.textFaint),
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
                          'مسؤول التواصل: ${s.contactPerson}',
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        ),
                      ],
                      if (s.phone != null && s.phone!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(s.phone!, style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                      ],
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      s.currentBalance.formatArabic(),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: balanceColor),
                    ),
                    Text(
                      s.hasPayable ? 'مستحق له علينا' : (s.hasAdvanceCredit ? 'رصيد مقدم لنا' : 'خالص'),
                      style: TextStyle(fontSize: 11, color: balanceColor, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                if (s.branchId != null)
                  PopupMenuButton<String>(
                  onSelected: (val) {
                    if (val == 'pay') {
                      _openPaymentDialog(supplier: s, accounts: state.moneyAccounts);
                    } else if (val == 'details') {
                      context.push('/parties/details/supplier/${s.id}');
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'pay',
                      child: Row(
                        children: [
                          Icon(AppIcons.moneyOut, size: 18, color: semantic.warning),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('سجل سداد / دفع', overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'details',
                      child: Row(
                        children: [
                          Icon(AppIcons.sales, size: 18, color: semantic.textPrimary),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('كشف الحساب وسجل السداد', overflow: TextOverflow.ellipsis)),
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
    final branchAccounts = state.moneyAccounts.length;
    final unassigned = state.unassignedMoneyAccounts;
    return Column(
      children: [
        if (state.moneyAccounts.length >= 2)
          Padding(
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
                label: const Text('تحويل نقدية بين الخزائن والحسابات'),
              ),
            ),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.lg),
            itemCount: branchAccounts + (unassigned.isEmpty ? 0 : unassigned.length + 1),
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              if (index >= branchAccounts) {
                if (index == branchAccounts) {
                  return const Padding(
                    padding: EdgeInsets.only(top: AppSpacing.md),
                    child: SectionHeader(title: 'حسابات قديمة تحتاج مراجعة الفرع'),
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
                        account.currentBalance.formatArabic(),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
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
                              : (acc.type == MoneyAccountType.wallet ? AppIcons.smartphone : AppIcons.treasury),
                          color: semantic.textPrimary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    acc.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: semantic.textPrimary,
                                    ),
                                  ),
                                ),
                                if (acc.isDefault) ...[
                                  const SizedBox(width: 8),
                                  const StatusPill(label: 'الافتراضي', tone: AppTone.success),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              acc.type.arabicName,
                              style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            acc.currentBalance.formatArabic(),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: semantic.success,
                            ),
                          ),
                          Text(
                            'الرصيد المتاح',
                            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                          ),
                        ],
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
