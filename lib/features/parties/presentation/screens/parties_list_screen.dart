import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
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
            icon: const Icon(Icons.receipt_long),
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
            icon: const Icon(Icons.refresh),
            tooltip: 'تحديث البيانات',
            onPressed: () => context.read<PartiesCubit>().loadParties(
                  merchantId: _merchantId,
                  branchId: _branchId,
                ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppTheme.emeraldAction,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.people_alt_outlined, size: 20), text: 'العملاء (Customers)'),
            Tab(icon: Icon(Icons.local_shipping_outlined, size: 20), text: 'الموردين (Suppliers)'),
            Tab(icon: Icon(Icons.account_balance_wallet_outlined, size: 20), text: 'الخزائن والحسابات'),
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
              backgroundColor: AppTheme.emeraldAction,
              icon: const Icon(Icons.person_add, color: Colors.white),
              label: const Text('إضافة عميل جديد', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            );
          } else if (_tabController.index == 1) {
            return FloatingActionButton.extended(
              onPressed: () async {
                await context.push('/parties/suppliers/new');
                if (context.mounted) {
                  context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
                }
              },
              backgroundColor: AppTheme.amberWarning,
              icon: const Icon(Icons.add_business, color: Colors.white),
              label: const Text('إضافة مورد جديد', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            );
          }
          return const SizedBox.shrink();
        },
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: BlocBuilder<PartiesCubit, PartiesState>(
          builder: (context, state) {
            if (state is PartiesLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            if (state is PartiesError) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: AppTheme.roseDanger),
                    const SizedBox(height: 12),
                    Text(state.message, style: const TextStyle(color: AppTheme.slateSecondary)),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () => context.read<PartiesCubit>().loadParties(
                            merchantId: _merchantId,
                            branchId: _branchId,
                          ),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              );
            }

            if (state is PartiesLoaded) {
              return Column(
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
              );
            }

            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildKpiMetricsHeader(PartiesLoaded state) {
    return Container(
      padding: const EdgeInsets.all(16),
      color: Colors.white,
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.roseLight.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.roseDanger.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: AppTheme.roseLight,
                    child: Icon(Icons.arrow_downward_rounded, color: AppTheme.roseDanger),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'إجمالي الآجل عند العملاء (Receivables)',
                          style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          state.totalReceivables.formatArabic(),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.roseDanger),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.amberLight.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.amberWarning.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: AppTheme.amberLight,
                    child: Icon(Icons.arrow_upward_rounded, color: AppTheme.amberWarning),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'إجمالي مديونيات الموردين (Payables)',
                          style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          state.totalPayables.formatArabic(),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.amberWarning),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterBar(PartiesLoaded state) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      color: Colors.white,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'ابحث بالاسم أو رقم الهاتف...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          context.read<PartiesCubit>().search('', merchantId: _merchantId);
                        },
                      )
                    : null,
              ),
              onChanged: (val) => context.read<PartiesCubit>().search(val, merchantId: _merchantId),
            ),
          ),
          const SizedBox(width: 12),
          FilterChip(
            label: const Text('عليهم مبالغ / مستحق فقط'),
            selected: state.filterOnlyWithBalance,
            onSelected: (val) => context.read<PartiesCubit>().toggleBalanceFilter(val, merchantId: _merchantId),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomersTab(PartiesLoaded state) {
    if (state.customers.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.people_outline, size: 56, color: AppTheme.slateSecondary),
            const SizedBox(height: 12),
            const Text('لا يوجد عملاء مسجلين', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () async {
                await context.push('/parties/customers/new');
                if (mounted) context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
              },
              icon: const Icon(Icons.add),
              label: const Text('إضافة عميل جديد'),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: state.customers.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final c = state.customers[index];
        final balanceColor = c.isDebtor
            ? AppTheme.roseDanger
            : (c.isCreditor ? AppTheme.emeraldAction : AppTheme.slateSecondary);

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppTheme.emeraldLight,
                  child: const Icon(Icons.person, color: AppTheme.emeraldAction),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (c.branchId == null)
                        const Text('غير معين لفرع — للعرض فقط'),
                      Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      if (c.phone != null && c.phone!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(c.phone!, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                      ],
                      if (c.creditLimit != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          'سقف الائتمان: ${c.creditLimit!.formatArabic()}',
                          style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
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
                    const PopupMenuItem(
                      value: 'collect',
                      child: Row(
                        children: [
                          Icon(Icons.arrow_downward, size: 18, color: AppTheme.emeraldAction),
                          SizedBox(width: 8),
                          Expanded(child: Text('سجل قبض / تحصيل', overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'details',
                      child: Row(
                        children: [
                          Icon(Icons.receipt_long, size: 18, color: AppTheme.slatePrimary),
                          SizedBox(width: 8),
                          Expanded(child: Text('كشف الحساب والذاكرة', overflow: TextOverflow.ellipsis)),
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
    if (state.suppliers.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.local_shipping_outlined, size: 56, color: AppTheme.slateSecondary),
            const SizedBox(height: 12),
            const Text('لا يوجد موردين مسجلين', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () async {
                await context.push('/parties/suppliers/new');
                if (mounted) context.read<PartiesCubit>().loadParties(merchantId: _merchantId, branchId: _branchId);
              },
              icon: const Icon(Icons.add_business),
              label: const Text('إضافة مورد جديد'),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.amberWarning),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: state.suppliers.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final s = state.suppliers[index];
        final balanceColor = s.hasPayable
            ? AppTheme.amberWarning
            : (s.hasAdvanceCredit ? AppTheme.emeraldAction : AppTheme.slateSecondary);

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppTheme.amberLight,
                  child: const Icon(Icons.business_rounded, color: AppTheme.amberWarning),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (s.branchId == null)
                        const Text('غير معين لفرع — للعرض فقط'),
                      Text(s.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      if (s.contactPerson != null && s.contactPerson!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text('مسؤول التواصل: ${s.contactPerson}', style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                      ],
                      if (s.phone != null && s.phone!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(s.phone!, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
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
                    const PopupMenuItem(
                      value: 'pay',
                      child: Row(
                        children: [
                          Icon(Icons.arrow_upward, size: 18, color: AppTheme.amberWarning),
                          SizedBox(width: 8),
                          Expanded(child: Text('سجل سداد / دفع', overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'details',
                      child: Row(
                        children: [
                          Icon(Icons.receipt_long, size: 18, color: AppTheme.slatePrimary),
                          SizedBox(width: 8),
                          Expanded(child: Text('كشف الحساب وسجل السداد', overflow: TextOverflow.ellipsis)),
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
    final branchAccounts = state.moneyAccounts.length;
    final unassigned = state.unassignedMoneyAccounts;
    return Column(
      children: [
        if (state.moneyAccounts.length >= 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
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
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('تحويل نقدية بين الخزائن والحسابات'),
              ),
            ),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: branchAccounts + (unassigned.isEmpty ? 0 : unassigned.length + 1),
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
        if (index >= branchAccounts) {
          if (index == branchAccounts) {
            return const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('حسابات قديمة تحتاج مراجعة الفرع',
                style: TextStyle(fontWeight: FontWeight.bold)),
            );
          }
          final account = unassigned[index - branchAccounts - 1];
          return Card(
            child: ListTile(
              leading: const Icon(Icons.history),
              title: Text(account.name),
              trailing: Text(account.currentBalance.formatArabic()),
            ),
          );
        }
        final acc = state.moneyAccounts[index];

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: const Color(0xFFF1F5F9),
                  child: Icon(
                    acc.type == MoneyAccountType.cash
                        ? Icons.point_of_sale
                        : (acc.type == MoneyAccountType.wallet ? Icons.smartphone : Icons.account_balance),
                    color: AppTheme.slatePrimary,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(acc.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          if (acc.isDefault) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.emeraldLight,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text('الافتراضي', style: TextStyle(fontSize: 10, color: AppTheme.emeraldAction)),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(acc.type.arabicName, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      acc.currentBalance.formatArabic(),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.emeraldAction),
                    ),
                    const Text('الرصيد المتاح', style: TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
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
