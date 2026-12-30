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
import '../../domain/models/money_account.dart';
import '../../domain/models/supplier.dart';
import '../cubit/disbursement_voucher_cubit.dart';
import '../cubit/disbursement_voucher_state.dart';

/// Screen for recording supplier disbursement voucher ("دفعت").
class DisbursementVoucherScreen extends StatelessWidget {
  final String? initialSupplierId;

  const DisbursementVoucherScreen({super.key, this.initialSupplierId});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<DisbursementVoucherCubit>(),
      child: _DisbursementVoucherContent(initialSupplierId: initialSupplierId),
    );
  }
}

class _DisbursementVoucherContent extends StatefulWidget {
  final String? initialSupplierId;

  const _DisbursementVoucherContent({this.initialSupplierId});

  @override
  State<_DisbursementVoucherContent> createState() => _DisbursementVoucherContentState();
}

class _DisbursementVoucherContentState extends State<_DisbursementVoucherContent> {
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

      context.read<DisbursementVoucherCubit>().loadInitialData(
        merchantId: device.merchantId,
        branchId: branchId,
        preselectedSupplierId: widget.initialSupplierId,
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
          icon: AppIcons.moneyOut,
          title: strings.tr('سند صرف وسداد مورد (دفعت)', 'Supplier Disbursement Voucher (Paid)'),
          compactTitle: strings.tr('سند صرف', 'Disbursement'),
          tone: AppTone.warning,
        ),
      ),
      body: BlocConsumer<DisbursementVoucherCubit, DisbursementVoucherState>(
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
                      'تم تسجيل سند الصرف والسداد بنجاح وتحديث الرصيد',
                      'Disbursement voucher recorded and balance updated',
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

          // Sync controller text if amount changed externally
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
                    // Supplier selection card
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
                                  color: semantic.warningContainer,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Icon(AppIcons.purchases, color: semantic.warning, size: 20),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.tr('المورد المدفوع له (الطرف الدائن)', 'Payee Supplier (Creditor)'),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<Supplier>(
                            initialValue: state.selectedSupplier,
                            itemHeight: null,
                            selectedItemBuilder: (context) => [
                              for (final party in state.suppliers)
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(party.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: strings.tr('اختر المورد', 'Select Supplier'),
                              prefixIcon: const Icon(AppIcons.store),
                            ),
                            items: state.suppliers.map((s) {
                              return DropdownMenuItem<Supplier>(
                                value: s,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(s.name),
                                      const SizedBox(height: 4),
                                      Text(
                                        s.hasPayable
                                            ? strings.tr(
                                                'مستحق له: ${strings.formatMoney(s.currentBalance)}',
                                                'Payable: ${strings.formatMoney(s.currentBalance)}',
                                              )
                                            : (s.hasAdvanceCredit
                                                  ? strings.tr(
                                                      'رصيد لنا: ${strings.formatMoney(s.currentBalance)}',
                                                      'Advance: ${strings.formatMoney(s.currentBalance)}',
                                                    )
                                                  : strings.tr('خالص', 'Settled')),

                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: s.hasPayable ? semantic.warning : semantic.success,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                            onChanged: (s) {
                              context.read<DisbursementVoucherCubit>().selectSupplier(s);
                              if (s != null && s.hasPayable) {
                                _amountController.text = s.currentBalance.majorUnits.toStringAsFixed(2);
                              }
                            },
                            validator: (val) => val == null
                                ? strings.tr('يرجى اختيار المورد', 'Please select a supplier')
                                : null,
                          ),
                          if (state.selectedSupplier != null) ...[
                            const SizedBox(height: 8),
                            Text(state.selectedSupplier!.name, style: Theme.of(context).textTheme.titleSmall),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: state.selectedSupplier!.hasPayable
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
                                          'رصيد المستحقات: ${strings.formatMoney(state.selectedSupplier!.currentBalance)}',
                                          'Payable Balance: ${strings.formatMoney(state.selectedSupplier!.currentBalance)}',
                                        ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: AppTypography.tabularFigures,
                                        ),
                                      ),
                                      Text(
                                        state.selectedSupplier!.hasPayable
                                            ? strings.tr(
                                                'مستحقات للمورد واجبة السداد',
                                                'Outstanding supplier balance due',
                                              )
                                            : strings.tr(
                                                'لا توجد مستحقات سابقة',
                                                'No prior outstanding balance',
                                              ),
                                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                                      ),
                                    ],
                                  ),
                                  if (state.selectedSupplier!.hasPayable)
                                    TextButton.icon(
                                      onPressed: () {
                                        final fullDebt = state.selectedSupplier!.currentBalance;
                                        _amountController.text = fullDebt.majorUnits.toStringAsFixed(2);
                                        context.read<DisbursementVoucherCubit>().setAmount(fullDebt);
                                      },
                                      icon: const Icon(AppIcons.doneAll, size: 16),
                                      label: Text(strings.tr('كامل المستحق', 'Full Balance')),
                                      style: TextButton.styleFrom(foregroundColor: semantic.warning),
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
                                  color: semantic.warningContainer,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Icon(AppIcons.credit, color: semantic.warning, size: 20),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.tr(
                                    'تفاصيل الصرف والمبلغ المدفوع',
                                    'Disbursement & Payment Details',
                                  ),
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
                                'المبلغ المدفوع ($currencySymbol) *',
                                'Paid Amount ($currencySymbol) *',
                              ),
                              prefixIcon: const Icon(AppIcons.price),
                            ),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            onChanged: (val) {
                              final d = double.tryParse(val) ?? 0.0;
                              context.read<DisbursementVoucherCubit>().setAmount(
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

                          // Source money account
                          DropdownButtonFormField<MoneyAccount>(
                            key: ValueKey(state.paymentMethod == 'cheque'),
                            initialValue: state.selectedAccount,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: strings.tr(
                                'جهة الصرف (الخزينة / الحساب المسحوب منه) *',
                                'Source Account (Cash Drawer / Account) *',
                              ),
                              prefixIcon: const Icon(AppIcons.wallet),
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
                            onChanged: (acc) => context.read<DisbursementVoucherCubit>().selectAccount(acc),
                            validator: (val) => val == null
                                ? strings.tr('يرجى اختيار جهة الصرف', 'Please select a source account')
                                : null,
                          ),
                          const SizedBox(height: 16),

                          // Payment method chips
                          Text(
                            strings.tr('طريقة الصرف / السداد:', 'Payment Method:'),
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
                                strings.tr('كاش من الدرج', 'Cash from Drawer'),
                                AppIcons.moneyOut,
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
                                strings.tr('محفظة إلكترونية', 'E-Wallet'),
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
                            onChanged: (val) =>
                                context.read<DisbursementVoucherCubit>().setReference(val.trim()),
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
                            onChanged: (val) => context.read<DisbursementVoucherCubit>().setNotes(val.trim()),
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
                                context.read<DisbursementVoucherCubit>().submitVoucher(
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
                        strings.tr('تسجيل سند الصرف والسداد', 'Record Disbursement Voucher'),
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
    DisbursementVoucherState state,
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
          context.read<DisbursementVoucherCubit>().setPaymentMethod(method);
        }
      },
    );
  }
}
