import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إدارة الخزينة والوردية (Cash Shift)'),
          backgroundColor: AppTheme.slatePrimary,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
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
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(state.errorMessage!), backgroundColor: AppTheme.roseDanger),
              );
            }
            if (state.justClosedShift != null) {
              final s = state.justClosedShift!;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    s.isBalanced
                        ? 'تم إقفال الوردية بنجاح — الرصيد مطابق تماماً'
                        : (s.hasDeficit
                            ? 'تم إقفال الوردية مع وجود عجز ${s.variance!.formatArabic()}'
                            : 'تم إقفال الوردية مع وجود زيادة ${s.variance!.formatArabic()}'),
                  ),
                  backgroundColor: s.isBalanced ? AppTheme.emeraldAction : (s.hasDeficit ? AppTheme.roseDanger : AppTheme.amberWarning),
                ),
              );
              _actualCashController.clear();
              _closingNotesController.clear();
              _liveCountedCash = const Money(0);
            }
          },
          builder: (context, state) {
            if (state.isLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Active Shift or Open Shift Card
                  if (!state.hasActiveShift)
                    _buildOpenShiftCard(context, state)
                  else
                    _buildActiveShiftDashboard(context, state),

                  const SizedBox(height: 24),

                  // Shifts History
                  _buildShiftsHistory(state),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildOpenShiftCard(BuildContext context, ShiftState state) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const CircleAvatar(
              radius: 32,
              backgroundColor: AppTheme.amberLight,
              child: Icon(Icons.lock_clock_rounded, size: 36, color: AppTheme.amberWarning),
            ),
            const SizedBox(height: 14),
            const Text(
              'الخزينة مقفلة حالياً',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
            ),
            const SizedBox(height: 6),
            const Text(
              'لبدء تسجيل المبيعات والعمليات النقدية، يرجى إدخال نقدية البداية بالدرج',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTheme.slateSecondary),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _openingCashController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'نقدية بداية الوردية (ج.م) *',
                prefixIcon: Icon(Icons.point_of_sale),
                hintText: '0.00',
              ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: state.isSubmitting
                    ? null
                    : () {
                        final val = double.tryParse(_openingCashController.text.trim()) ?? 0.0;
                        if (_merchantId != null && _branchId != null) {
                          context.read<ShiftCubit>().openShift(
                                merchantId: _merchantId!,
                                branchId: _branchId!,
                                openingCash: Money.fromMajor(val),
                              );
                        }
                      },
                icon: state.isSubmitting
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.lock_open_rounded),
                label: const Text('بدء وردية جديدة (فتح الخزينة)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emeraldAction,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveShiftDashboard(BuildContext context, ShiftState state) {
    final shift = state.activeShift!;
    final summary = state.summary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Shift Header Status
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.emeraldLight,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.emeraldAction.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.radio_button_checked, color: AppTheme.emeraldAction, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الوردية الحالية #${shift.shiftNumber} (جارية ومفتوحة)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF065F46)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'بدأت في: ${shift.openedAt.year}/${shift.openedAt.month}/${shift.openedAt.day} - الساعة ${shift.openedAt.hour}:${shift.openedAt.minute.toString().padLeft(2, '0')}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF047857)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Metrics Grid
        if (summary != null) ...[
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.8,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              _buildMetricCard('رصيد الافتتاح', summary.openingCash.formatArabic(), Icons.login, AppTheme.slateSecondary),
              _buildMetricCard('مبيعات نقدية', summary.cashSales.formatArabic(), Icons.shopping_cart_checkout, AppTheme.emeraldAction),
              _buildMetricCard('مقبوضات (قبضت)', summary.cashCollections.formatArabic(), Icons.arrow_downward, const Color(0xFF0D9488)),
              _buildMetricCard('مدفوعات (دفعت)', summary.cashDisbursements.formatArabic(), Icons.arrow_upward, AppTheme.amberWarning),
              _buildMetricCard('مصروفات (صرفت)', summary.cashExpenses.formatArabic(), Icons.receipt_long, AppTheme.roseDanger),
              if (summary.cashRefunds.isPositive)
                _buildMetricCard('ردّ نقدي للعملاء', summary.cashRefunds.formatArabic(), Icons.reply, AppTheme.roseDanger),
              if (summary.cashSupplierRefunds.isPositive)
                _buildMetricCard(
                  'مبالغ نقدية مستردة من الموردين',
                  summary.cashSupplierRefunds.formatArabic(),
                  Icons.south_west,
                  AppTheme.emeraldAction,
                ),
              _buildMetricCard(
                'صافي المتوقع بالدرج',
                summary.expectedCash.formatArabic(),
                Icons.savings_rounded,
                const Color(0xFF0284C7),
                isHighlighted: true,
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Shift Closing Reconciliation Card
          Card(
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.fact_check_outlined, color: AppTheme.slatePrimary),
                      SizedBox(width: 8),
                      Text(
                        'إقفال الوردية والمطابقة الفعلية (Shift Closing)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _actualCashController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'النقدية الفعلية بالدرج (العد الفعلي) ج.م *',
                      prefixIcon: Icon(Icons.attach_money),
                    ),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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

                      final bgColor = isMatched ? AppTheme.emeraldLight : (isDeficit ? AppTheme.roseLight : AppTheme.amberLight);
                      final textColor = isMatched ? const Color(0xFF065F46) : (isDeficit ? AppTheme.roseDanger : const Color(0xFF92400E));
                      final icon = isMatched ? Icons.check_circle : (isDeficit ? Icons.warning_amber_rounded : Icons.add_circle_outline);
                      final label = isMatched
                          ? 'الرصيد الفعلي مطابق تماماً للمتوقع'
                          : (isDeficit ? 'يوجد عجز نقدي بقيمة: ${variance.formatArabic()}' : 'توجد زيادة نقدية بقيمة: +${variance.formatArabic()}');

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(icon, color: textColor, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                label,
                                style: TextStyle(fontWeight: FontWeight.bold, color: textColor, fontSize: 13),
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
                      prefixIcon: Icon(Icons.notes),
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 18),

                  ElevatedButton.icon(
                    onPressed: state.isSubmitting
                        ? null
                        : () async {
                            final val = double.tryParse(_actualCashController.text.trim());
                            if (val == null || val < 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('يرجى إدخال النقدية الفعلية المحسوبة في الدرج')),
                              );
                              return;
                            }

                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('تأكيد إقفال الوردية والخزينة'),
                                content: Text('هل أنت متأكد من إقفال الوردية #${shift.shiftNumber} بالنقدية الفعلية ${_liveCountedCash.formatArabic()}؟'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
                                  ElevatedButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.slatePrimary, foregroundColor: Colors.white),
                                    child: const Text('تأكيد الإقفال'),
                                  ),
                                ],
                              ),
                            );

                            if (confirm == true && context.mounted) {
                              context.read<ShiftCubit>().closeShift(
                                    actualCash: Money.fromMajor(val),
                                    closingNotes: _closingNotesController.text.trim().isEmpty ? null : _closingNotesController.text.trim(),
                                  );
                            }
                          },
                    icon: state.isSubmitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.lock_rounded),
                    label: const Text('إقفال الوردية والخزينة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.slatePrimary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMetricCard(String title, String value, IconData icon, Color color, {bool isHighlighted = false}) {
    return Card(
      color: isHighlighted ? const Color(0xFFF0F9FF) : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShiftsHistory(ShiftState state) {
    if (state.history.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'سجل الورديات السابقة (Shift History)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
        ),
        const SizedBox(height: 10),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: state.history.length,
          separatorBuilder: (context, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final s = state.history[index];
            final varianceColor = s.isBalanced
                ? AppTheme.emeraldAction
                : (s.hasDeficit ? AppTheme.roseDanger : AppTheme.amberWarning);

            return Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFF1F5F9),
                  child: Text('#${s.shiftNumber}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.slatePrimary)),
                ),
                title: Text(
                  'وردية #${s.shiftNumber} (${s.status.arabicName})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                subtitle: Text(
                  'افتتاح: ${s.openingCash.formatArabic()} • ${s.openedAt.year}/${s.openedAt.month}/${s.openedAt.day}',
                  style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                ),
                trailing: s.isClosed && s.variance != null
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            s.isBalanced ? 'مطابق' : (s.hasDeficit ? 'عجز: ${s.variance!.formatArabic()}' : 'زيادة: ${s.variance!.formatArabic()}'),
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: varianceColor),
                          ),
                          Text(
                            'الفعلي: ${s.actualCash?.formatArabic() ?? "-"}',
                            style: const TextStyle(fontSize: 10, color: AppTheme.slateSecondary),
                          ),
                        ],
                      )
                    : const Text('جارية', style: TextStyle(color: AppTheme.emeraldAction, fontWeight: FontWeight.bold)),
              ),
            );
          },
        ),
      ],
    );
  }
}
