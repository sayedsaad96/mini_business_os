import '../../domain/models/cash_shift.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/loading_view.dart';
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

  String? _merchantId;
  String? _branchId;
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
        title: const Text('إدارة الخزينة والوردية (Cash Shift)'),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: 'تحديث الأرقام',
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
                  ? 'تم إقفال الوردية بنجاح — الرصيد مطابق تماماً'
                  : (s.hasDeficit
                      ? 'تم إقفال الوردية مع وجود عجز ${s.variance!.formatArabic()}'
                      : 'تم إقفال الوردية مع وجود زيادة ${s.variance!.formatArabic()}'),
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
            'الخزينة مقفلة حالياً',
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w700, color: semantic.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            'لبدء تسجيل المبيعات والعمليات النقدية، يرجى إدخال نقدية البداية بالدرج',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 13, color: semantic.textSecondary, height: 1.6),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _openingCashController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'نقدية بداية الوردية (ج.م) *',
              prefixIcon: Icon(AppIcons.pointOfSale),
              hintText: '0.00',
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
                      final val =
                          double.tryParse(_openingCashController.text.trim()) ?? 0.0;
                      if (_merchantId != null && _branchId != null) {
                        context.read<ShiftCubit>().openShift(
                              merchantId: _merchantId!,
                              branchId: _branchId!,
                              openingCash: Money.fromMajor(val),
                            );
                      }
                    },
              icon: state.isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(AppIcons.lock, size: 18),
              label: const Text('بدء وردية جديدة (فتح الخزينة)', style: TextStyle(fontSize: 15)),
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
                      'الوردية الحالية #${shift.shiftNumber} (جارية ومفتوحة)',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: semantic.successOnContainer),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'بدأت في: ${shift.openedAt.year}/${shift.openedAt.month}/${shift.openedAt.day} - الساعة ${shift.openedAt.hour}:${shift.openedAt.minute.toString().padLeft(2, '0')}',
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
              _metric('رصيد الافتتاح', summary.openingCash.formatArabic(), AppIcons.login, AppTone.neutral),
              _metric('مبيعات نقدية', summary.cashSales.formatArabic(), AppIcons.cart, AppTone.success),
              _metric('مقبوضات (قبضت)', summary.cashCollections.formatArabic(), AppIcons.moneyIn, AppTone.success),
              _metric('مدفوعات (دفعت)', summary.cashDisbursements.formatArabic(), AppIcons.moneyOut, AppTone.warning),
              _metric('مصروفات (صرفت)', summary.cashExpenses.formatArabic(), AppIcons.expenses, AppTone.danger),
              if (summary.cashRefunds.isPositive)
                _metric('ردّ نقدي للعملاء', summary.cashRefunds.formatArabic(), AppIcons.returns, AppTone.danger),
              if (summary.cashSupplierRefunds.isPositive)
                _metric(
                  'مبالغ نقدية مستردة من الموردين',
                  summary.cashSupplierRefunds.formatArabic(),
                  AppIcons.moneyIn,
                  AppTone.success,
                ),
              _metric(
                'صافي المتوقع بالدرج',
                summary.expectedCash.formatArabic(),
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
                    const Expanded(
                      child: Text(
                        'إقفال الوردية والمطابقة الفعلية (Shift Closing)',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _actualCashController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'النقدية الفعلية بالدرج (العد الفعلي) ج.م *',
                    prefixIcon: Icon(AppIcons.price),
                  ),
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: semantic.textPrimary),
                  onChanged: (val) {
                    final d = double.tryParse(val) ?? 0.0;
                    setState(() {
                      _liveCountedCash = Money.fromMajor(d);
                    });
                  },
                ),
                const SizedBox(height: 12),

                // Real-time variance preview
                if (_actualCashController.text.isNotEmpty) ...[
                  Builder(builder: (context) {
                    final variance = summary.calculateVariance(_liveCountedCash);
                    final isMatched = variance == Money.zero();
                    final isDeficit = variance < Money.zero();

                    final tone = isMatched
                        ? AppTone.success
                        : (isDeficit ? AppTone.danger : AppTone.warning);
                    final (accent, container) = tone.resolveColors(context);
                    final icon = isMatched
                        ? AppIcons.success
                        : (isDeficit ? AppIcons.warning : AppIcons.moneyIn);
                    final label = isMatched
                        ? 'الرصيد الفعلي مطابق تماماً للمتوقع'
                        : (isDeficit
                            ? 'يوجد عجز نقدي بقيمة: ${variance.formatArabic()}'
                            : 'توجد زيادة نقدية بقيمة: +${variance.formatArabic()}');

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
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات وتفاصيل إقفال الوردية (اختياري)',
                    prefixIcon: Icon(AppIcons.note),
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
                              'يرجى إدخال النقدية الفعلية المحسوبة في الدرج',
                              type: AppSnackBarType.warning,
                            );
                            return;
                          }

                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('تأكيد إقفال الوردية والخزينة'),
                              content: Text(
                                  'هل أنت متأكد من إقفال الوردية #${shift.shiftNumber} بالنقدية الفعلية ${_liveCountedCash.formatArabic()}؟'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('إلغاء')),
                                FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('تأكيد الإقفال'),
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
                  label: const Text('إقفال الوردية والخزينة', style: TextStyle(fontSize: 15)),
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
          'سجل الورديات السابقة (Shift History)',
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
                        'وردية #${s.shiftNumber} (${s.status.arabicName})',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                    ),
                    if (s.isClosed && s.variance != null)
                      StatusPill(
                        label: s.isBalanced
                            ? 'مطابق'
                            : (s.hasDeficit
                                ? 'عجز: ${s.variance!.formatArabic()}'
                                : 'زيادة: ${s.variance!.formatArabic()}'),
                        tone: tone,
                      ),
                  ],
                ),
                subtitle: Text(
                  'افتتاح: ${s.openingCash.formatArabic()} • ${s.openedAt.year}/${s.openedAt.month}/${s.openedAt.day}',
                  style: TextStyle(
                      fontSize: 11,
                      color: AppSemanticColors.of(context).textSecondary),
                ),
                trailing: s.isClosed
                    ? Text(
                        'الفعلي: ${s.actualCash?.formatArabic() ?? "-"}',
                        style: TextStyle(
                            fontSize: 10,
                            color: AppSemanticColors.of(context).textSecondary),
                      )
                    : const StatusPill(label: 'جارية', tone: AppTone.success),
              ),
            );
          },
        ),
      ],
    );
  }
}
