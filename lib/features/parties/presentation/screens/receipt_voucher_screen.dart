import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/money_account.dart';
import '../cubit/receipt_voucher_cubit.dart';
import '../cubit/receipt_voucher_state.dart';

/// Screen for recording customer collection voucher ("قبضت").
class ReceiptVoucherScreen extends StatelessWidget {
  final String? initialCustomerId;

  const ReceiptVoucherScreen({super.key, this.initialCustomerId});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<ReceiptVoucherCubit>(),
      child: _ReceiptVoucherContent(initialCustomerId: initialCustomerId),
    );
  }
}

class _ReceiptVoucherContent extends StatefulWidget {
  final String? initialCustomerId;

  const _ReceiptVoucherContent({this.initialCustomerId});

  @override
  State<_ReceiptVoucherContent> createState() => _ReceiptVoucherContentState();
}

class _ReceiptVoucherContentState extends State<_ReceiptVoucherContent> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _refController = TextEditingController();
  final _notesController = TextEditingController();

  String? _merchantId;
  String? _branchId;

  @override
  void initState() {
    super.initState();
    _loadPrerequisites();
  }

  Future<void> _loadPrerequisites() async {
    final actRepo = getIt<ActivationRepository>();
    final device = await actRepo.getActiveDevice();
    final branchId = device?.branchId;

    if (device != null && branchId != null && mounted) {
      setState(() {
        _merchantId = device.merchantId;
        _branchId = branchId;
      });

      context.read<ReceiptVoucherCubit>().loadInitialData(
        merchantId: device.merchantId,
        branchId: branchId,
        preselectedCustomerId: widget.initialCustomerId,
      );
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _refController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.moneyIn,
          title: strings.tr('سند قبض نقدية وتحصيل (قبضت)', 'Cash Receipt Voucher (Collected)'),
          compactTitle: strings.tr('سند قبض', 'Receipt'),
          tone: AppTone.success,
        ),
      ),
      body: BlocConsumer<ReceiptVoucherCubit, ReceiptVoucherState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
          }
          if (state.isSuccess) {
            showAppSnackBar(
              context,
              state.paymentMethod == 'cheque'
                  ? strings.tr('تم تسجيل الشيك بحالة معلق', 'Cheque registered as pending')
                  : strings.tr(
                      'تم تسجيل سند القبض بنجاح وتحديث الرصيد',
                      'Receipt voucher recorded and balance updated',
                    ),
              type: AppSnackBarType.success,
            );
            context.pop(true);
          }
        },
        builder: (context, state) {
          final semantic = AppSemanticColors.of(context);
          final currencySymbol = state.amount.currency.localizedSymbol(strings.isEnglish);
          if (state.isLoading) {
            return const LoadingView(items: 6);
          }

          // Sync controller text if amount changed externally (e.g. auto filled)
          if (state.amount.isPositive && _amountController.text.isEmpty) {
            _amountController.text = state.amount.majorUnits.toStringAsFixed(2);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: PageContainer(
              maxWidth: 800,
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Customer selection card
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: semantic.successContainer,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Icon(AppIcons.person, color: semantic.success, size: 20),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.tr('العميل المستلم منه (الطرف المدين)', 'Payer Customer (Debtor)'),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<Customer>(
                            initialValue: state.selectedCustomer,
                            itemHeight: null,
                            selectedItemBuilder: (context) => [
                              for (final party in state.customers)
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(party.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: strings.tr('اختر العميل', 'Select Customer'),
                              prefixIcon: const Icon(AppIcons.customers),
                            ),
                            items: state.customers.map((c) {
                              return DropdownMenuItem<Customer>(
                                value: c,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(c.name),
                                      const SizedBox(height: 4),
                                      Text(
                                        c.isDebtor
                                            ? strings.tr(
                                                'عليه: ${strings.formatMoney(c.currentBalance)}',
                                                'Owes: ${strings.formatMoney(c.currentBalance)}',
                                              )
                                            : (c.isCreditor
                                                  ? strings.tr(
                                                      'له: ${strings.formatMoney(c.currentBalance)}',
                                                      'Credit: ${strings.formatMoney(c.currentBalance)}',
                                                    )
                                                  : strings.tr('خالص', 'Settled')),

                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: AppTypography.tabularFigures,
                                          color: c.isDebtor ? semantic.warning : semantic.success,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                            onChanged: (c) {
                              context.read<ReceiptVoucherCubit>().selectCustomer(c);
                              if (c != null && c.isDebtor) {
                                _amountController.text = c.currentBalance.majorUnits.toStringAsFixed(2);
                              }
                            },
                            validator: (val) => val == null
                                ? strings.tr('يرجى اختيار العميل', 'Please select a customer')
                                : null,
                          ),
                          if (state.selectedCustomer != null) ...[
                            const SizedBox(height: 8),
                            Text(state.selectedCustomer!.name, style: Theme.of(context).textTheme.titleSmall),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: state.selectedCustomer!.isDebtor
                                    ? semantic.warningContainer
                                    : semantic.innerTile,
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        strings.tr(
                                          'رصيد الحساب الحالي: ${strings.formatMoney(state.selectedCustomer!.currentBalance)}',
                                          'Current Account Balance: ${strings.formatMoney(state.selectedCustomer!.currentBalance)}',
                                        ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: AppTypography.tabularFigures,
                                        ),
                                      ),
                                      Text(
                                        state.selectedCustomer!.isDebtor
                                            ? strings.tr(
                                                'مستحق عليه ديون سابقة',
                                                'Has previous outstanding balance',
                                              )
                                            : strings.tr(
                                                'لا توجد ديون مستحقة عليه',
                                                'No outstanding balance due',
                                              ),
                                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                                      ),
                                    ],
                                  ),
                                  if (state.selectedCustomer!.isDebtor)
                                    TextButton.icon(
                                      onPressed: () {
                                        final fullDebt = state.selectedCustomer!.currentBalance;
                                        _amountController.text = fullDebt.majorUnits.toStringAsFixed(2);
                                        context.read<ReceiptVoucherCubit>().setAmount(fullDebt);
                                      },
                                      icon: const Icon(AppIcons.doneAll, size: 16),
                                      label: Text(strings.tr('كامل المستحق', 'Full Balance')),
                                      style: TextButton.styleFrom(foregroundColor: semantic.success),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Payment details card
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: semantic.successContainer,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Icon(AppIcons.wallet, color: semantic.success, size: 20),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.tr('تفاصيل التحصيل والمبلغ', 'Collection & Amount Details'),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          // Amount
                          TextFormField(
                            controller: _amountController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: strings.tr(
                                'المبلغ المقبوض ($currencySymbol) *',
                                'Received Amount ($currencySymbol) *',
                              ),
                              prefixIcon: const Icon(AppIcons.price),
                            ),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            onChanged: (val) {
                              final d = double.tryParse(val) ?? 0.0;
                              context.read<ReceiptVoucherCubit>().setAmount(
                                Money.fromMajor(d, currency: state.amount.currency),
                              );
                            },
                            validator: (val) {
                              final d = double.tryParse(val ?? '') ?? 0.0;
                              if (d <= 0) {
                                return strings.tr(
                                  'يرجى إدخال مبلغ صحيح أكبر من الصفر',
                                  'Please enter a valid amount greater than zero',
                                );
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),

                          // Target money account
                          DropdownButtonFormField<MoneyAccount>(
                            key: ValueKey(state.paymentMethod == 'cheque'),
                            initialValue: state.selectedAccount,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: strings.tr(
                                'جهة استلام النقدية (الخزينة / الحساب) *',
                                'Receiving Account (Cash Drawer / Account) *',
                              ),
                              prefixIcon: const Icon(AppIcons.treasury),
                            ),
                            items: state.moneyAccounts
                                .where(
                                  (acc) =>
                                      state.paymentMethod != 'cheque' || acc.type == MoneyAccountType.bank,
                                )
                                .map((acc) {
                                  return DropdownMenuItem(
                                    value: acc,
                                    child: Text('${acc.name} (${strings.formatMoney(acc.currentBalance)})'),
                                  );
                                })
                                .toList(),
                            onChanged: (acc) => context.read<ReceiptVoucherCubit>().selectAccount(acc),
                            validator: (val) => val == null
                                ? strings.tr('يرجى اختيار الخزينة', 'Please select a receiving account')
                                : null,
                          ),
                          const SizedBox(height: 16),

                          // Payment method chips
                          Text(
                            strings.tr('طريقة القبض / التحصيل:', 'Collection Method:'),
                            style: TextStyle(fontSize: 13, color: semantic.textSecondary),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              _buildMethodChip(
                                context,
                                state,
                                'cash',
                                strings.tr('كاش (نقدي)', 'Cash'),
                                AppIcons.moneyIn,
                              ),
                              _buildMethodChip(
                                context,
                                state,
                                'instapay',
                                strings.tr('إنستاباي', 'InstaPay'),
                                AppIcons.bolt,
                              ),
                              _buildMethodChip(
                                context,
                                state,
                                'wallet',
                                strings.tr('محفظة (فودافون كاش)', 'E-Wallet (Vodafone Cash)'),
                                AppIcons.wallet,
                              ),
                              _buildMethodChip(
                                context,
                                state,
                                'bank_transfer',
                                strings.tr('تحويل بنكي', 'Bank Transfer'),
                                AppIcons.treasury,
                              ),
                              _buildMethodChip(
                                context,
                                state,
                                'cheque',
                                strings.tr('شيك', 'Cheque'),
                                AppIcons.cheques,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Reference number & notes
                          TextFormField(
                            controller: _refController,
                            decoration: InputDecoration(
                              labelText: state.paymentMethod == 'cheque'
                                  ? strings.tr('رقم الشيك *', 'Cheque Number *')
                                  : strings.tr(
                                      'رقم الإيصال / الحوالة / العملية (اختياري)',
                                      'Receipt / Transfer / Reference # (Optional)',
                                    ),
                              prefixIcon: const Icon(AppIcons.tag),
                            ),
                            onChanged: (val) => context.read<ReceiptVoucherCubit>().setReference(val.trim()),
                            validator: (val) =>
                                state.paymentMethod == 'cheque' && (val == null || val.trim().isEmpty)
                                ? strings.tr('يرجى إدخال رقم الشيك', 'Please enter the cheque number')
                                : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _notesController,
                            decoration: InputDecoration(
                              labelText: strings.tr(
                                'ملاحظات وتفاصيل إضافية (اختياري)',
                                'Additional Notes & Details (Optional)',
                              ),
                              prefixIcon: const Icon(AppIcons.note),
                            ),
                            maxLines: 2,
                            onChanged: (val) => context.read<ReceiptVoucherCubit>().setNotes(val.trim()),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Submit button
                    FilledButton.icon(
                      onPressed: state.isSubmitting
                          ? null
                          : () {
                              if (_formKey.currentState!.validate() &&
                                  _merchantId != null &&
                                  _branchId != null) {
                                context.read<ReceiptVoucherCubit>().submitVoucher(
                                  merchantId: _merchantId!,
                                  branchId: _branchId!,
                                );
                              }
                            },
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                      icon: state.isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(AppIcons.success),
                      label: Text(
                        strings.tr('تسجيل سند القبض', 'Record Receipt Voucher'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMethodChip(
    BuildContext context,
    ReceiptVoucherState state,
    String method,
    String label,
    IconData icon,
  ) {
    final isSelected = state.paymentMethod == method;
    return ChoiceChip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) {
          context.read<ReceiptVoucherCubit>().setPaymentMethod(method);
        }
      },
    );
  }
}
