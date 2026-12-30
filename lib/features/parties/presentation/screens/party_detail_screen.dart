import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/documents/business_document_service.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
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
      showAppSnackBar(
        context,
        context.tr('تم حفظ الأقساط', 'Installments saved'),
        type: AppSnackBarType.success,
      );
      await _loadData();
    }
  }

  Future<void> _exportStatementPdf() async {
    final branchId = _branchId;
    final merchantId = _merchantId;
    final isCustomer = widget.partyType == PartyType.customer;
    final partyName = isCustomer ? _customer?.name : _supplier?.name;
    final balance = isCustomer
        ? _customer?.currentBalance
        : _supplier?.currentBalance;
    if (branchId == null ||
        merchantId == null ||
        partyName == null ||
        balance == null) {
      return;
    }
    final cubitState = _partiesCubit.state;
    final txs = cubitState is PartiesLoaded
        ? cubitState.selectedPartyTransactions
        : const <PartyTransaction>[];
    final isEnglish = context.isEnglish;
    try {
      var businessName = 'Mini Business OS';
      if (getIt.isRegistered<SettingsRepository>()) {
        try {
          final settings = await getIt<SettingsRepository>().getSettings(
            merchantId,
            branchId: branchId,
          );
          businessName = settings.businessName;
        } catch (_) {
          // Keep fallback business name.
        }
      }
      final service = getIt.isRegistered<BusinessDocumentService>()
          ? getIt<BusinessDocumentService>()
          : const BusinessDocumentService();
      final destination = getIt.isRegistered<ExportDestination>()
          ? getIt<ExportDestination>()
          : const ExportDestination();
      final bytes = await service.buildPartyStatementPdf(
        branchId: branchId,
        businessName: businessName,
        partyName: partyName,
        partyId: widget.partyId,
        currentBalance: balance,
        transactions: txs,
        language: isEnglish
            ? DocumentLanguage.english
            : DocumentLanguage.arabic,
      );
      final result = await destination.deliver(
        name: 'statement-${widget.partyId}.pdf',
        mimeType: 'application/pdf',
        bytes: bytes,
      );
      if (!mounted || result == ExportResult.cancelled) return;
      showAppSnackBar(
        context,
        result == ExportResult.saved
            ? context.tr(
                'تم حفظ كشف الحساب PDF بنجاح',
                'Statement PDF saved successfully',
              )
            : context.tr(
                'تم تجهيز كشف الحساب للمشاركة',
                'Statement PDF is ready to share',
              ),
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr(
          'تعذر تصدير كشف الحساب: $e',
          'Failed to export statement: $e',
        ),
        type: AppSnackBarType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final isCustomer = widget.partyType == PartyType.customer;
    final partyName = isCustomer
        ? (_customer?.name ?? '')
        : (_supplier?.name ?? '');

    return BlocProvider.value(
      value: _partiesCubit,
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(
            icon: isCustomer ? AppIcons.person : AppIcons.store,
            title: isCustomer
                ? strings.tr(
                    'كشف حساب عميل: $partyName',
                    'Customer Statement: $partyName',
                  )
                : strings.tr(
                    'كشف حساب مورد: $partyName',
                    'Supplier Statement: $partyName',
                  ),
            tone: isCustomer ? AppTone.success : AppTone.warning,
          ),
          actions: [
            if ((isCustomer &&
                    _customer != null &&
                    !_customer!.isWalkIn &&
                    _customer!.branchId != null) ||
                (!isCustomer &&
                    _supplier != null &&
                    _supplier!.branchId != null))
              IconButton(
                key: const Key('party-detail-edit-button'),
                icon: const Icon(AppIcons.edit),
                tooltip: strings.tr('تعديل البيانات', 'Edit Details'),
                onPressed: () async {
                  await context.push(
                    isCustomer
                        ? '/parties/customers/${widget.partyId}/edit'
                        : '/parties/suppliers/${widget.partyId}/edit',
                  );
                  if (mounted) await _loadData();
                },
              ),
            if (_customer != null || _supplier != null)
              IconButton(
                key: const Key('party-export-statement-button'),
                icon: const Icon(AppIcons.share),
                tooltip: strings.tr('تصدير كشف الحساب PDF', 'Export Statement PDF'),
                onPressed: _exportStatementPdf,
              ),
            IconButton(
              icon: const Icon(AppIcons.refresh),
              tooltip: strings.tr('تحديث كشف الحساب', 'Refresh Statement'),
              onPressed: _loadData,
            ),
          ],
        ),
        body: AppSwitcher(
          child: _isLoading
              ? const LoadingView(items: 6, key: ValueKey('party-detail-loading'))
              : (_customer == null && _supplier == null)
                  ? KeyedSubtree(
                      key: const ValueKey('party-detail-missing'),
                      child: EmptyStateView(
                        icon: AppIcons.person,
                        title: strings.tr(
                          'الطرف غير متاح في هذا الفرع',
                          'Party is not available in this branch',
                        ),
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey('party-detail-content'),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: PageContainer(
                          maxWidth: 960,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              StaggeredEntrance(index: 0, child: _buildCommercialMemoryHeader(isCustomer)),
                              const SizedBox(height: 24),
                              _buildStatementOfAccountHeader(),
                              const SizedBox(height: 12),
                              StaggeredEntrance(index: 1, child: _buildTransactionList()),
                            ],
                          ),
                        ),
                      ),
                    ),
        ),
      ),
    );
  }

  Widget _buildCommercialMemoryHeader(bool isCustomer) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final balance = isCustomer
        ? _customer!.currentBalance
        : _supplier!.currentBalance;
    final phone = isCustomer ? _customer!.phone : _supplier!.phone;
    final address = isCustomer ? _customer!.address : _supplier!.address;
    final notes = isCustomer ? _customer!.notes : _supplier!.notes;
    final contactPerson = !isCustomer ? _supplier!.contactPerson : null;

    final AppTone statusTone;
    final String statusLabel;

    if (isCustomer) {
      if (balance.isPositive) {
        statusTone = AppTone.danger;
        statusLabel = strings.tr('مستحق عليه للمحل (مدين)', 'Owes the store (Debit)');
      } else if (balance.isNegative) {
        statusTone = AppTone.success;
        statusLabel = strings.tr('له رصيد مقدم (دائن)', 'Has advance credit (Credit)');
      } else {
        statusTone = AppTone.neutral;
        statusLabel = strings.tr('الحساب خالص (صفر)', 'Account settled (Zero)');
      }
    } else {
      if (balance.isPositive) {
        statusTone = AppTone.warning;
        statusLabel = strings.tr('مديونية مستحقة للمورد علينا', 'Payable owed to supplier');
      } else if (balance.isNegative) {
        statusTone = AppTone.success;
        statusLabel = strings.tr('رصيد مقدم لنا عند المورد', 'Advance credit with supplier');
      } else {
        statusTone = AppTone.neutral;
        statusLabel = strings.tr('الحساب خالص (صفر)', 'Account settled (Zero)');
      }
    }

    final (statusColor, statusContainer) = statusTone.resolveColors(context);

    return AppCard(
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: isCustomer ? semantic.successContainer : semantic.warningContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(
                  isCustomer ? AppIcons.person : AppIcons.store,
                  color: isCustomer ? semantic.success : semantic.warning,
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
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: semantic.textPrimary,
                      ),
                    ),
                    if (contactPerson != null && contactPerson.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        strings.tr('مسؤول التواصل: $contactPerson', 'Contact: $contactPerson'),
                        style: TextStyle(
                          fontSize: 13,
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                    if (phone != null && phone.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            AppIcons.phone,
                            size: 14,
                            color: semantic.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            phone,
                            style: TextStyle(
                              fontSize: 13,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (address != null && address.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            AppIcons.location,
                            size: 14,
                            color: semantic.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            address,
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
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
                  color: statusContainer,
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
                      strings.formatMoney(balance),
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
            Divider(color: semantic.gridDivider),
            const SizedBox(height: 8),
            Text(
              strings.tr('ملاحظات: $notes', 'Notes: $notes'),
              style: TextStyle(
                fontSize: 12,
                color: semantic.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Quick Action Bar
          if (_customer?.isWalkIn != true)
            FilledButton.icon(
              onPressed: _openPaymentDialog,
              icon: Icon(
                isCustomer ? AppIcons.moneyIn : AppIcons.moneyOut,
              ),
              label: Text(
                isCustomer
                    ? strings.tr('سجل تحصيل / قبض من العميل', 'Record Customer Receipt')
                    : strings.tr('سجل سداد / دفع للمورد', 'Record Supplier Payment'),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: isCustomer ? semantic.success : semantic.warning,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          if (_customer?.isWalkIn != true)
            TextButton.icon(
              onPressed: _openScheduleDialog,
              icon: const Icon(AppIcons.calendar),
              label: Text(strings.tr('إعداد أقساط فاتورة', 'Set Up Invoice Installments')),
            ),
        ],
      ),
    );
  }

  Widget _buildStatementOfAccountHeader() {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    return Row(
      children: [
        Icon(
          AppIcons.sales,
          color: semantic.textPrimary,
          size: 22,
        ),
        const SizedBox(width: 8),
        Text(
          strings.tr('كشف الحساب وسجل الحركات', 'Statement of Account'),
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: semantic.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildTransactionList() {
    final strings = context.l10n;
    return BlocBuilder<PartiesCubit, PartiesState>(
      builder: (context, state) {
        if (state is! PartiesLoaded) {
          return const SizedBox.shrink();
        }

        final txs = state.selectedPartyTransactions;
        if (txs.isEmpty) {
          return EmptyStateView(
            icon: AppIcons.inbox,
            title: strings.tr(
              'لا توجد حركات مسجلة في كشف الحساب حتى الآن',
              'No transactions recorded in this statement yet',
            ),
          );
        }

        final semantic = AppSemanticColors.of(context);

        return ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: txs.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final tx = txs[index];
            final isCredit = tx.direction == TransactionDirection.credit;

            return AppCard(
              padding: const EdgeInsets.all(14),
              radius: 10,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: isCredit ? semantic.successContainer : semantic.dangerContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isCredit ? AppIcons.success : AppIcons.add,
                      color: isCredit ? semantic.success : semantic.danger,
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
                              tx.transactionType.localizedName(strings.isEnglish),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: semantic.textPrimary,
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
                                  color: semantic.innerTile,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  tx.moneyAccountName!,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          strings.formatDateTime(tx.createdAt),
                          style: TextStyle(
                            fontSize: 11,
                            color: semantic.textSecondary,
                          ),
                        ),
                        if (tx.notes != null && tx.notes!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            tx.notes!,
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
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
                        '${isCredit ? '-' : '+'}${strings.formatMoney(tx.amount)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isCredit ? semantic.success : semantic.danger,
                        ),
                      ),
                      Text(
                        tx.direction.localizedName(strings.isEnglish),
                        style: TextStyle(
                          fontSize: 11,
                          color: semantic.textSecondary,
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
