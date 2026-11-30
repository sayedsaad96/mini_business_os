import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_colors.dart';
import '../../../../../core/design/app_icons.dart';
import '../../../../../core/money/money.dart';
import '../../../../../core/quantity/quantity_input.dart';
import '../../../domain/models/payment_allocation.dart';
import '../../../domain/models/party_transaction.dart';
import '../../cubit/parties_cubit.dart';

class PaymentScheduleDialog extends StatefulWidget {
  final String merchantId, branchId, partyId;
  final PartyType partyType;
  const PaymentScheduleDialog({
    super.key,
    required this.merchantId,
    required this.branchId,
    required this.partyId,
    required this.partyType,
  });

  @override
  State<PaymentScheduleDialog> createState() => _PaymentScheduleDialogState();
}

class _ScheduleRow {
  final amount = TextEditingController();
  DateTime date = DateTime.now();
}

class _PaymentScheduleDialogState extends State<PaymentScheduleDialog> {
  List<PaymentTarget>? targets;
  PaymentTarget? selected;
  String? error;
  bool saving = false;
  bool _hasReview = false;
  final rows = [_ScheduleRow(), _ScheduleRow()];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await context.read<PartiesCubit>().getPaymentTargets(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        partyType: widget.partyType,
        partyId: widget.partyId,
      );
      if (mounted) {
        setState(() {
          targets = result
              .where(
                (t) =>
                    t.installmentId == null &&
                    !t.needsReview &&
                    !t.isReopenedBalance,
              )
              .toList();
          _hasReview = result.any((t) => t.needsReview);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = 'تعذر تحميل الفواتير: $e');
    }
  }

  @override
  void dispose() {
    for (final row in rows) {
      row.amount.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final target = selected;
    if (saving || target == null) return;
    final drafts = <PaymentInstallmentDraft>[];
    var total = BigInt.zero;
    for (final row in rows) {
      final currency = target.outstanding.currency;
      final Money amount;
      try {
        amount = Money(
          parseQuantityInput(
            row.amount.text,
            scale: currency.scaleFactor,
          ).rawValue,
          currency: currency,
        );
      } on ArgumentError {
        setState(() => error = 'مبلغ القسط غير صحيح');
        return;
      }
      if (!amount.isPositive) {
        setState(() => error = 'يجب أن يكون مبلغ كل قسط أكبر من صفر');
        return;
      }
      total += BigInt.from(amount.minorUnits);
      drafts.add(PaymentInstallmentDraft(
        amount: amount,
        dueDate: row.date,
        calendarDate: true,
      ));
    }
    if (total != BigInt.from(target.outstanding.minorUnits)) {
      setState(() => error = 'يجب أن يساوي مجموع الأقساط المبلغ المستحق');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await context.read<PartiesCubit>().createPaymentSchedule(
        merchantId: widget.merchantId,
        branchId: widget.branchId,
        partyType: widget.partyType,
        partyId: widget.partyId,
        invoiceId: target.invoiceId,
        installments: drafts,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = 'تعذر حفظ الأقساط: $e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return AlertDialog(
      title: const Text('إعداد أقساط الفاتورة'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (targets == null && error == null)
                const CircularProgressIndicator(),
              if (targets != null && targets!.isEmpty)
                const Text('لا توجد فواتير متاحة لإعداد الأقساط'),
              if (_hasReview)
                const Text(
                  'بعض الفواتير تحتاج مراجعة سندات قديمة قبل الجدولة.',
                ),
              if (targets != null && targets!.isNotEmpty) ...[
                DropdownButtonFormField<PaymentTarget>(
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'الفاتورة'),
                  items: targets!
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(
                            '${t.invoiceNumber} - ${t.outstanding.formatArabic()}',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: saving
                      ? null
                      : (value) => setState(() => selected = value),
                ),
                for (final row in rows)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: row.amount,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'مبلغ القسط',
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: saving
                            ? null
                            : () async {
                                final date = await showDatePicker(
                                  context: context,
                                  initialDate: row.date,
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime(2100),
                                );
                                if (date != null && mounted) {
                                  setState(() => row.date = date);
                                }
                              },
                        child: Text(
                          '${row.date.year}/${row.date.month}/${row.date.day}',
                        ),
                      ),
                      if (rows.length > 1)
                        IconButton(
                          onPressed: saving
                              ? null
                              : () => setState(() {
                                  rows.remove(row);
                                  row.amount.dispose();
                                }),
                          icon: const Icon(AppIcons.delete),
                        ),
                    ],
                  ),
                TextButton.icon(
                  onPressed: saving
                      ? null
                      : () => setState(() => rows.add(_ScheduleRow())),
                  icon: const Icon(AppIcons.add),
                  label: const Text('إضافة قسط'),
                ),
              ],
              if (error != null)
                Text(error!, style: TextStyle(color: semantic.danger)),
              if (targets == null && error != null)
                TextButton(
                  onPressed: _load,
                  child: const Text('إعادة المحاولة'),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: saving || selected == null ? null : _save,
          child: const Text('حفظ الأقساط'),
        ),
      ],
    );
  }
}
