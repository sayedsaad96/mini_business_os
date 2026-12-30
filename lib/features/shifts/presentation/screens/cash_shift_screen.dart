import '../../domain/models/cash_shift.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/money/money_input.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../cubit/shift_cubit.dart';
import '../cubit/shift_state.dart';

/// Screen for Cash Drawer Shift Management & Variance Reconciliation (إقفال الخزينة والوردية).
class CashShiftScreen extends StatelessWidget {
  const CashShiftScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<ShiftCubit>(),
      child: const _CashShiftContent(),
    );
  }
}

class _CashShiftContent extends StatefulWidget {
  const _CashShiftContent();

  @override
  State<_CashShiftContent> createState() => _CashShiftContentState();
}

class _CashShiftContentState extends State<_CashShiftContent> {
  final _openingCashController = TextEditingController();
  final _actualCashController = TextEditingController();
  final _closingNotesController = TextEditingController();

  Currency _currency = Currency.egp;
  String? _merchantId;
  String? _branchId;
  String? _openingCashError;
  Money _liveCountedCash = const Money(0);

  @override
  void initState() {
    super.initState();
    _loadPrerequisites();
  }

  Future<void> _loadPrerequisites() async {
    final actRepo = getIt<ActivationRepository>();
    final merchant = await actRepo.getActiveMerchant();
    final branch = await actRepo.getActiveBranch();

    if (merchant != null && branch != null && mounted) {
      setState(() {
        _currency = Currency.fromCode(merchant.currency);
        _merchantId = merchant.id;
        _branchId = branch.id;
      });

      context.read<ShiftCubit>().loadActiveShift(branchId: branch.id);
    }
  }

  @override
  void dispose() {
    _openingCashController.dispose();
    _actualCashController.dispose();
    _closingNotesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.shifts,
          title: context.tr('إدارة الخزينة والوردية', 'Cash Drawer & Shifts'),
          tone: AppTone.neutral,
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث الأرقام', 'Refresh figures'),
            onPressed: () {
              if (_branchId != null) {
                context.read<ShiftCubit>().loadActiveShift(branchId: _branchId!);
              }
            },
          ),
        ],
      ),
      body: BlocConsumer<ShiftCubit, ShiftState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            showAppSnackBar(context, state.errorMessage!, type: AppSnackBarType.error);
          }
          if (state.justClosedShift != null) {
            final s = state.justClosedShift!;
            showAppSnackBar(
              context,
              s.isBalanced
                  ? context.tr(
                      'تم إقفال الوردية بنجاح — الرصيد مطابق تماماً',
                      'Shift closed successfully — balance matched exactly',
                    )
                  : (s.hasDeficit
                      ? context.tr(
                          'تم إقفال الوردية مع وجود عجز ${context.formatMoney(s.variance!)}',
                          'Shift closed with a shortage of ${context.formatMoney(s.variance!)}',
                        )
                      : context.tr(
                          'تم إقفال الوردية مع وجود زيادة ${context.formatMoney(s.variance!)}',
                          'Shift closed with a surplus of ${context.formatMoney(s.variance!)}',
                        )),
              type: s.isBalanced
                  ? AppSnackBarType.success
                  : (s.hasDeficit ? AppSnackBarType.error : AppSnackBarType.warning),
            );
            _actualCashController.clear();
            _closingNotesController.clear();
            _liveCountedCash = const Money(0);
          }
        },
        builder: (context, state) {
          if (state.isLoading) {
            return const LoadingView(items: 6);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: PageContainer(
              maxWidth: 960,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Active Shift or Open Shift Card
                  if (!state.hasActiveShift)
                    _buildOpenShiftCard(context, state)
                  else
                    _buildActiveShiftDashboard(context, state),

                  const SizedBox(height: AppSpacing.xl),

                  // Shifts History
                  _buildShiftsHistory(context, state),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildOpenShiftCard(BuildContext context, ShiftState state) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.warning.resolveColors(context);

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: container, shape: BoxShape.circle),
            child: Icon(AppIcons.shifts, size: 32, color: accent),
          ),
          const SizedBox(height: 14),
          Text(
            context.tr(
              'الخزينة مقفلة حالياً',
              'Cash drawer is currently closed',
            ),
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w700, color: semantic.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            context.tr(
              'لبدء تسجيل المبيعات والعمليات النقدية، يرجى إدخال نقدية البداية بالدرج',
              'Enter the opening drawer cash to start recording sales and cash transactions',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 13, color: semantic.textSecondary, height: 1.6),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _openingCashController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) {
              if (_openingCashError != null) {
                setState(() => _openingCashError = null);
              }
            },
            decoration: InputDecoration(
              labelText: context.tr(
                'نقدية بداية الوردية (${_currency.localizedSymbol(context.isEnglish)}) *',
                'Opening Cash (${_currency.localizedSymbol(context.isEnglish)}) *',
              ),
              prefixIcon: const Icon(AppIcons.pointOfSale),
              hintText: '0.00',
              errorText: _openingCashError,
              errorMaxLines: 2,
            ),
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: semantic.textPrimary),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: state.isSubmitting
                  ? null
                  : () {
                      final raw = _openingCashController.text.trim();
                      if (raw.isEmpty) {
                        setState(() {
                          _openingCashError = context.tr(
                            'يرجى إدخال نقدية بداية الوردية (أدخل 0 إذا كان الدرج فارغاً)',
                            'Please enter opening cash (enter 0 if the drawer is empty)',
                          );
                        });
                        return;
                      }
                      Money? parsed;
                      try {
                        parsed = parseOptionalNonNegativeMoney(
                          raw,
                          currency: _currency,
                        );
                      } on ArgumentError {
                        parsed = null;
                      }
                      if (parsed == null) {
                        setState(() {
                          _openingCashError = context.tr(
                            'يرجى إدخال مبلغ صحيح غير سالب (بحد أقصى منزلتين عشريتين)',
                            'Please enter a valid non-negative amount (up to 2 decimal places)',
                          );
                        });
                        return;
                      }
                      setState(() => _openingCashError = null);
                      if (_merchantId != null && _branchId != null) {
                        context.read<ShiftCubit>().openShift(
                              merchantId: _merchantId!,
                              branchId: _branchId!,
                              openingCash: parsed,
                            );
                      }
                    },
              icon: state.isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(AppIcons.lock, size: 18),
              label: Text(
                context.tr(
                  'بدء وردية جديدة (فتح الخزينة)',
                  'Start New Shift (Open Drawer)',
                ),
                style: const TextStyle(fontSize: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveShiftDashboard(BuildContext context, ShiftState state) {
    final semantic = AppSemanticColors.of(context);
    final shift = state.activeShift!;
    final summary = state.summary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Shift Header Status
        Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: semantic.successContainer,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: semantic.success.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Icon(AppIcons.success, color: semantic.success, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        'الوردية الحالية #${shift.shiftNumber} (جارية ومفتوحة)',
                        'Current Shift #${shift.shiftNumber} (Open)',
                      ),
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: semantic.successOnContainer),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.tr(
                        'بدأت في: ${context.l10n.formatDateTime(shift.openedAt)}',
                        'Started at: ${context.l10n.formatDateTime(shift.openedAt)}',
                      ),
                      style: TextStyle(
                          fontSize: 12, color: semantic.successOnContainer),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Metrics Grid
        if (summary != null) ...[
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 700 ? 4 : 2;
            final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
            final cards = <Widget>[
              _metric(
                context.tr('رصيد الافتتاح', 'Opening Cash'),
                context.formatMoney(summary.openingCash),
                AppIcons.login,
                AppTone.neutral,
              ),
              _metric(
                context.tr('مبيعات نقدية', 'Cash Sales'),
                context.formatMoney(summary.cashSales),
                AppIcons.cart,
                AppTone.success,
              ),
              _metric(
                context.tr('مقبوضات (قبضت)', 'Collections (Received)'),
                context.formatMoney(summary.cashCollections),
                AppIcons.moneyIn,
                AppTone.success,
              ),
              _metric(
                context.tr('مدفوعات (دفعت)', 'Disbursements (Paid)'),
                context.formatMoney(summary.cashDisbursements),
                AppIcons.moneyOut,
                AppTone.warning,
              ),
              _metric(
                context.tr('مصروفات (صرفت)', 'Expenses (Spent)'),
                context.formatMoney(summary.cashExpenses),
                AppIcons.expenses,
                AppTone.danger,
              ),
              if (summary.cashRefunds.isPositive)
                _metric(
                  context.tr('ردّ نقدي للعملاء', 'Customer Cash Refunds'),
                  context.formatMoney(summary.cashRefunds),
                  AppIcons.returns,
                  AppTone.danger,
                ),
              if (summary.cashSupplierRefunds.isPositive)
                _metric(
                  context.tr(
                    'مبالغ نقدية مستردة من الموردين',
                    'Supplier Cash Refunds',
                  ),
                  context.formatMoney(summary.cashSupplierRefunds),
                  AppIcons.moneyIn,
                  AppTone.success,
                ),
              _metric(
                context.tr('صافي المتوقع بالدرج', 'Expected Cash in Drawer'),
                context.formatMoney(summary.expectedCash),
                AppIcons.treasury,
                AppTone.info,
              ),
            ];
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < cards.length; i++)
                  SizedBox(
                    width: width,
                    child: StaggeredEntrance(index: i, child: cards[i]),
                  ),
              ],
            );
          }),
          const SizedBox(height: 20),

          // Shift Closing Reconciliation Card
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.audit, color: semantic.textPrimary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.tr(
                          'إقفال الوردية والمطابقة الفعلية',
                          'Shift Closing & Reconciliation',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _actualCashController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'النقدية الفعلية بالدرج (العد الفعلي) ${_currency.localizedSymbol(context.isEnglish)} *',
                      'Actual Cash in Drawer (${_currency.localizedSymbol(context.isEnglish)}) *',
                    ),
                    prefixIcon: const Icon(AppIcons.price),
                  ),
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: semantic.textPrimary),
                  onChanged: (val) {
                    final d = double.tryParse(val) ?? 0.0;
                    setState(() {
                      _liveCountedCash = Money.fromMajor(
                        d,
                        currency: summary.expectedCash.currency,
                      );
                    });
                  },
                ),
                const SizedBox(height: 12),

                // Real-time variance preview
                if (_actualCashController.text.isNotEmpty) ...[
                  Builder(builder: (context) {
                    final variance = summary.calculateVariance(_liveCountedCash);
                    final isMatched = variance.isZero;
                    final isDeficit = variance.isNegative;

                    final tone = isMatched
                        ? AppTone.success
                        : (isDeficit ? AppTone.danger : AppTone.warning);
                    final (accent, container) = tone.resolveColors(context);
                    final icon = isMatched
                        ? AppIcons.success
                        : (isDeficit ? AppIcons.warning : AppIcons.moneyIn);
                    final label = isMatched
                        ? context.tr(
                            'الرصيد الفعلي مطابق تماماً للمتوقع',
                            'Actual cash matches expected balance exactly',
                          )
                        : (isDeficit
                            ? context.tr(
                                'يوجد عجز نقدي بقيمة: ${context.formatMoney(variance)}',
                                'Cash shortage of: ${context.formatMoney(variance)}',
                              )
                            : context.tr(
                                'توجد زيادة نقدية بقيمة: +${context.formatMoney(variance)}',
                                'Cash surplus of: +${context.formatMoney(variance)}',
                              ));

                    return Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: container,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Row(
                        children: [
                          Icon(icon, color: accent, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              label,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                  fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 12),
                ],

                TextField(
                  controller: _closingNotesController,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'ملاحظات وتفاصيل إقفال الوردية (اختياري)',
                      'Closing Notes (optional)',
                    ),
                    prefixIcon: const Icon(AppIcons.note),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 18),

                FilledButton.icon(
                  onPressed: state.isSubmitting
                      ? null
                      : () async {
                          final val =
                              shift.status == ShiftStatus.closePendingApproval
                                  ? shift.actualCash!.minorUnits / 100
                                  : double.tryParse(_actualCashController.text.trim());
                          if (val == null || val < 0) {
                            showAppSnackBar(
                              context,
                              context.tr(
                                'يرجى إدخال النقدية الفعلية المحسوبة في الدرج',
                                'Please enter the actual cash counted in the drawer',
                              ),
                              type: AppSnackBarType.warning,
                            );
                            return;
                          }

                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(
                                context.tr(
                                  'تأكيد إقفال الوردية والخزينة',
                                  'Confirm Shift Closing',
                                ),
                              ),
                              content: Text(
                                context.tr(
                                  'هل أنت متأكد من إقفال الوردية #${shift.shiftNumber} بالنقدية الفعلية ${context.formatMoney(_liveCountedCash)}؟',
                                  'Are you sure you want to close shift #${shift.shiftNumber} with actual cash of ${context.formatMoney(_liveCountedCash)}?',
                                ),
                              ),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(context.l10n.cancel)),
                                FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: Text(
                                    context.tr(
                                      'تأكيد الإقفال',
                                      'Confirm Close',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );

                          if (confirm == true && context.mounted) {
                            context.read<ShiftCubit>().closeShift(
                                  actualCash: shift.status == ShiftStatus.closePendingApproval ? shift.actualCash! : Money.fromMajor(val),
                                  requestApproval: (review) => showDialog<String>(context: context, barrierDismissible: false, builder: (_) => ManagerOverrideDialog.forShift(review)),
                                  closingNotes: shift.status == ShiftStatus.closePendingApproval ? shift.closingNotes :
                                      _closingNotesController.text.trim().isEmpty
                                          ? null
                                          : _closingNotesController.text.trim(),
                                );
                          }
                        },
                  icon: state.isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(AppIcons.lock, size: 18),
                  label: Text(
                    context.tr(
                      'إقفال الوردية والخزينة',
                      'Close Shift & Drawer',
                    ),
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _metric(String title, String value, IconData icon, AppTone tone) {
    return KpiCard(label: title, value: value, icon: icon, accentTone: tone);
  }

  Widget _buildShiftsHistory(BuildContext context, ShiftState state) {
    if (state.history.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('سجل الورديات السابقة', 'Shift History'),
          style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppSemanticColors.of(context).textPrimary),
        ),
        const SizedBox(height: 10),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: state.history.length,
          separatorBuilder: (context, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final s = state.history[index];
            final tone = s.isBalanced
                ? AppTone.success
                : (s.hasDeficit ? AppTone.danger : AppTone.warning);

            return AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppSemanticColors.of(context).innerTile,
                  child: Text(
                    '#${s.shiftNumber}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppSemanticColors.of(context).textPrimary,
                        fontSize: 12),
                  ),
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr(
                          'وردية #${s.shiftNumber} (${s.status.localizedName(context.isEnglish)})',
                          'Shift #${s.shiftNumber} (${s.status.localizedName(context.isEnglish)})',
                        ),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                    ),
                    if (s.isClosed && s.variance != null)
                      StatusPill(
                        label: s.isBalanced
                            ? context.tr('مطابق', 'Balanced')
                            : (s.hasDeficit
                                ? context.tr(
                                    'عجز: ${context.formatMoney(s.variance!)}',
                                    'Shortage: ${context.formatMoney(s.variance!)}',
                                  )
                                : context.tr(
                                    'زيادة: ${context.formatMoney(s.variance!)}',
                                    'Surplus: ${context.formatMoney(s.variance!)}',
                                  )),
                        tone: tone,
                      ),
                  ],
                ),
                subtitle: Text(
                  context.tr(
                    'افتتاح: ${context.formatMoney(s.openingCash)} • ${context.l10n.formatDate(s.openedAt)}',
                    'Opened: ${context.formatMoney(s.openingCash)} • ${context.l10n.formatDate(s.openedAt)}',
                  ),
                  style: TextStyle(
                      fontSize: 11,
                      fontFeatures: AppTypography.tabularFigures,
                      color: AppSemanticColors.of(context).textSecondary),
                ),
                trailing: s.isClosed
                    ? Text(
                        context.tr(
                          'الفعلي: ${s.actualCash != null ? context.formatMoney(s.actualCash!) : "-"}',
                          'Actual: ${s.actualCash != null ? context.formatMoney(s.actualCash!) : "-"}',
                        ),
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTypography.tabularFigures,
                            color: AppSemanticColors.of(context).textSecondary),
                      )
                    : StatusPill(
                        label: context.tr('جارية', 'Open'),
                        tone: AppTone.success,
                        showDot: true,
                      ),
              ),
            );
          },
        ),
      ],
    );
  }
}
