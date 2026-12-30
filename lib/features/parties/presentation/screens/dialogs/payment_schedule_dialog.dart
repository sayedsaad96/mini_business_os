import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../app/app_strings.dart';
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
              .where((t) => t.installmentId == null && !t.needsReview && !t.isReopenedBalance)
              .toList();
          _hasReview = result.any((t) => t.needsReview);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = context.tr('تعذر تحميل الفواتير: $e', 'Failed to load invoices: $e'));
      }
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
          parseQuantityInput(row.amount.text, scale: currency.scaleFactor).rawValue,
          currency: currency,
        );
      } on ArgumentError {
        setState(() => error = context.tr('مبلغ القسط غير صحيح', 'Invalid installment amount'));
        return;
      }
      if (!amount.isPositive) {
        setState(
          () => error = context.tr(
            'يجب أن يكون مبلغ كل قسط أكبر من صفر',
            'Each installment amount must be greater than zero',
          ),
        );
        return;
      }
      total += BigInt.from(amount.minorUnits);
      drafts.add(PaymentInstallmentDraft(amount: amount, dueDate: row.date, calendarDate: true));
    }
    if (total != BigInt.from(target.outstanding.minorUnits)) {
      setState(
        () => error = context.tr(
          'يجب أن يساوي مجموع الأقساط المبلغ المستحق',
          'Total installments must equal the remaining balance',
        ),
      );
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
      if (mounted) {
        setState(() => error = context.tr('تعذر حفظ الأقساط: $e', 'Failed to save installments: $e'));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(strings.tr('إعداد أقساط الفاتورة', 'Set Up Invoice Installments')),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (targets == null && error == null) const CircularProgressIndicator(),
            if (targets != null && targets!.isEmpty)
              Text(
                strings.tr(
                  'لا توجد فواتير متاحة لإعداد الأقساط',
                  'No invoices available for installment scheduling',
                ),
              ),
            if (_hasReview)
              Text(
                strings.tr(
                  'بعض الفواتير تحتاج مراجعة سندات قديمة قبل الجدولة.',
                  'Some invoices require review of legacy vouchers before scheduling.',
                ),
              ),
            if (targets != null && targets!.isNotEmpty) ...[
              DropdownButtonFormField<PaymentTarget>(
                initialValue: selected,
                itemHeight: null,
                selectedItemBuilder: (context) => [
                  for (final t in targets!)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(t.invoiceNumber, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                isExpanded: true,
                decoration: InputDecoration(labelText: strings.tr('الفاتورة', 'Invoice')),
                items: targets!
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text('${t.invoiceNumber}\n${strings.formatMoney(t.outstanding)}'),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: saving ? null : (value) => setState(() => selected = value),
              ),
              if (selected != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('${selected!.invoiceNumber} — ${strings.formatMoney(selected!.outstanding)}'),
                ),
              for (final row in rows)
                Padding(
                  key: ObjectKey(row),
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 4,
                    children: [
                      TextField(
                        controller: row.amount,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: strings.tr('مبلغ القسط', 'Installment Amount'),
                        ),
                      ),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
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
                            child: Text(strings.formatDate(row.date)),
                          ),
                          if (rows.length > 1)
                            IconButton(
                              onPressed: saving
                                  ? null
                                  : () => setState(() {
                                      rows.remove(row);
                                      row.amount.dispose();
                                    }),
                              tooltip: strings.tr('حذف القسط', 'Remove installment'),
                              icon: const Icon(AppIcons.delete),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              TextButton.icon(
                onPressed: saving ? null : () => setState(() => rows.add(_ScheduleRow())),
                icon: const Icon(AppIcons.add),
                label: Text(strings.tr('إضافة قسط', 'Add Installment')),
              ),
            ],
            if (error != null) Text(error!, style: TextStyle(color: semantic.danger)),
            if (targets == null && error != null) TextButton(onPressed: _load, child: Text(strings.retry)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: Text(strings.cancel)),
        FilledButton(
          onPressed: saving || selected == null ? null : _save,
          child: Text(strings.tr('حفظ الأقساط', 'Save Installments')),
        ),
      ],
    );
  }
}
