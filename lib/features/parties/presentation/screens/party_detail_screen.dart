import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/money_account.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/repositories/party_repository.dart';
import '../cubit/parties_cubit.dart';
import '../cubit/parties_state.dart';
import 'dialogs/payment_collection_dialog.dart';
import 'dialogs/payment_schedule_dialog.dart';

class PartyDetailScreen extends StatefulWidget {
  final String partyId;
  final PartyType partyType;

  const PartyDetailScreen({
    super.key,
    required this.partyId,
    required this.partyType,
  });

  @override
  State<PartyDetailScreen> createState() => _PartyDetailScreenState();
}

class _PartyDetailScreenState extends State<PartyDetailScreen> {
  late final PartiesCubit _partiesCubit;
  Customer? _customer;
  Supplier? _supplier;
  List<MoneyAccount> _moneyAccounts = [];
  bool _isLoading = true;
  String? _merchantId;
  String? _branchId;

  @override
  void initState() {
    super.initState();
    _partiesCubit = getIt<PartiesCubit>();
    _loadData();
  }

  Future<void> _loadData() async {
    final partyRepo = getIt<PartyRepository>();
    final activationRepo = getIt<ActivationRepository>();

    final device = await activationRepo.getActiveDevice();
    _merchantId = device?.merchantId;
    _branchId = device?.branchId;

    if (_merchantId == null || _branchId == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    if (widget.partyType == PartyType.customer) {
      _customer = await partyRepo.getCustomerById(
        widget.partyId,
        merchantId: _merchantId,
        branchId: _branchId,
      );
    } else {
      _supplier = await partyRepo.getSupplierById(
        widget.partyId,
        merchantId: _merchantId,
        branchId: _branchId,
      );
    }

    _moneyAccounts = await partyRepo.getMoneyAccounts(
      merchantId: _merchantId,
      branchId: _branchId,
    );
    await _partiesCubit.loadParties(
      merchantId: _merchantId,
      branchId: _branchId,
    );
    await _partiesCubit.loadPartyTransactions(widget.partyId, widget.partyType);

    if (mounted) setState(() => _isLoading = false);
  }

  @override
  void dispose() {
    _partiesCubit.close();
    super.dispose();
  }

  void _openPaymentDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        return BlocProvider.value(
          value: _partiesCubit,
          child: PaymentCollectionDialog(
            customer: _customer,
            supplier: _supplier,
            moneyAccounts: _moneyAccounts,
            merchantId: _merchantId!,
            branchId: _branchId!,
          ),
        );
      },
    );

    if (result == true) {
      await _loadData();
    }
  }

  Future<void> _openScheduleDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => BlocProvider.value(
        value: _partiesCubit,
        child: PaymentScheduleDialog(
          merchantId: _merchantId!,
          branchId: _branchId!,
          partyId: widget.partyId,
          partyType: widget.partyType,
        ),
      ),
    );
    if (result == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم حفظ الأقساط')));
      await _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCustomer = widget.partyType == PartyType.customer;
    final partyName = isCustomer
        ? (_customer?.name ?? '')
        : (_supplier?.name ?? '');

    return BlocProvider.value(
      value: _partiesCubit,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isCustomer
                ? 'كشف حساب عميل: $partyName'
                : 'كشف حساب مورد: $partyName',
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث كشف الحساب',
              onPressed: _loadData,
            ),
          ],
        ),
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : (_customer == null && _supplier == null)
              ? const Center(child: Text('الطرف غير متاح في هذا الفرع'))
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildCommercialMemoryHeader(isCustomer),
                      const SizedBox(height: 24),
                      _buildStatementOfAccountHeader(),
                      const SizedBox(height: 12),
                      _buildTransactionList(),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildCommercialMemoryHeader(bool isCustomer) {
    final balance = isCustomer
        ? _customer!.currentBalance
        : _supplier!.currentBalance;
    final phone = isCustomer ? _customer!.phone : _supplier!.phone;
    final address = isCustomer ? _customer!.address : _supplier!.address;
    final notes = isCustomer ? _customer!.notes : _supplier!.notes;
    final contactPerson = !isCustomer ? _supplier!.contactPerson : null;

    final Color statusColor;
    final String statusLabel;

    if (isCustomer) {
      if (balance.isPositive) {
        statusColor = AppTheme.roseDanger;
        statusLabel = 'مستحق عليه للمحل (مدين)';
      } else if (balance.isNegative) {
        statusColor = AppTheme.emeraldAction;
        statusLabel = 'له رصيد مقدم (دائن)';
      } else {
        statusColor = AppTheme.slateSecondary;
        statusLabel = 'الحساب خالص (صفر)';
      }
    } else {
      if (balance.isPositive) {
        statusColor = AppTheme.amberWarning;
        statusLabel = 'مديونية مستحقة للمورد علينا';
      } else if (balance.isNegative) {
        statusColor = AppTheme.emeraldAction;
        statusLabel = 'رصيد مقدم لنا عند المورد';
      } else {
        statusColor = AppTheme.slateSecondary;
        statusLabel = 'الحساب خالص (صفر)';
      }
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: isCustomer
                    ? AppTheme.emeraldLight
                    : AppTheme.amberLight,
                child: Icon(
                  isCustomer ? Icons.person_rounded : Icons.business_rounded,
                  color: isCustomer
                      ? AppTheme.emeraldAction
                      : AppTheme.amberWarning,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCustomer ? _customer!.name : _supplier!.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.slatePrimary,
                      ),
                    ),
                    if (contactPerson != null && contactPerson.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'مسؤول التواصل: $contactPerson',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.slateSecondary,
                        ),
                      ),
                    ],
                    if (phone != null && phone.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.phone_outlined,
                            size: 14,
                            color: AppTheme.slateSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            phone,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.slateSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (address != null && address.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 14,
                            color: AppTheme.slateSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            address,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.slateSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              // Balance summary card
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      balance.formatArabic(),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (notes != null && notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(color: Color(0xFFF1F5F9)),
            const SizedBox(height: 8),
            Text(
              'ملاحظات: $notes',
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.slateSecondary,
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Quick Action Bar
          if (_customer?.isWalkIn != true)
            ElevatedButton.icon(
              onPressed: _openPaymentDialog,
              icon: Icon(
                isCustomer
                    ? Icons.arrow_downward_rounded
                    : Icons.arrow_upward_rounded,
              ),
              label: Text(
                isCustomer
                    ? 'سجل تحصيل / قبض من العميل'
                    : 'سجل سداد / دفع للمورد',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: isCustomer
                    ? AppTheme.emeraldAction
                    : AppTheme.amberWarning,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          if (_customer?.isWalkIn != true)
            TextButton.icon(
              onPressed: _openScheduleDialog,
              icon: const Icon(Icons.calendar_month_outlined),
              label: const Text('إعداد أقساط فاتورة'),
            ),
        ],
      ),
    );
  }

  Widget _buildStatementOfAccountHeader() {
    return Row(
      children: [
        const Icon(
          Icons.receipt_long_rounded,
          color: AppTheme.slatePrimary,
          size: 22,
        ),
        const SizedBox(width: 8),
        const Text(
          'كشف الحساب وسجل الحركات (Statement of Account)',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: AppTheme.slatePrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildTransactionList() {
    return BlocBuilder<PartiesCubit, PartiesState>(
      builder: (context, state) {
        if (state is! PartiesLoaded) {
          return const SizedBox.shrink();
        }

        final txs = state.selectedPartyTransactions;
        if (txs.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Center(
              child: Column(
                children: [
                  Icon(
                    Icons.inbox_outlined,
                    size: 48,
                    color: AppTheme.slateSecondary,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'لا توجد حركات مسجلة في كشف الحساب حتى الآن',
                    style: TextStyle(color: AppTheme.slateSecondary),
                  ),
                ],
              ),
            ),
          );
        }

        final df = DateFormat('yyyy/MM/dd - hh:mm a');

        return ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: txs.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final tx = txs[index];
            final isCredit = tx.direction == TransactionDirection.credit;

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: isCredit
                        ? AppTheme.emeraldLight
                        : AppTheme.roseLight,
                    child: Icon(
                      isCredit
                          ? Icons.check_circle_outline
                          : Icons.add_circle_outline,
                      color: isCredit
                          ? AppTheme.emeraldAction
                          : AppTheme.roseDanger,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              tx.transactionType.arabicName,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            if (tx.moneyAccountName != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  tx.moneyAccountName!,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: AppTheme.slateSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          df.format(tx.createdAt),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.slateSecondary,
                          ),
                        ),
                        if (tx.notes != null && tx.notes!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            tx.notes!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.slateSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${isCredit ? '-' : '+'}${tx.amount.formatArabic()}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isCredit
                              ? AppTheme.emeraldAction
                              : AppTheme.roseDanger,
                        ),
                      ),
                      Text(
                        tx.direction.arabicName,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.slateSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
