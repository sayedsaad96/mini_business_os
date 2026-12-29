import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/di/injection.dart';
import '../../data/services/historical_return_credit_reconciliation.dart';
import '../../domain/models/return_item_record.dart';
import '../../domain/models/return_record.dart';

class HistoricalReturnCreditDialog extends StatefulWidget {
  const HistoricalReturnCreditDialog({
    super.key,
    required this.record,
    required this.item,
  });

  final ReturnRecord record;
  final ReturnItemRecord item;

  @override
  State<HistoricalReturnCreditDialog> createState() =>
      _HistoricalReturnCreditDialogState();
}

class _HistoricalReturnCreditDialogState
    extends State<HistoricalReturnCreditDialog> {
  final _reason = TextEditingController();
  HistoricalReturnCreditQuote? _quote;
  String Function(AppStrings)? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final record = widget.record;
    try {
      final quote = await getIt<HistoricalReturnCreditReconciliation>().preview(
        merchantId: record.merchantId,
        branchId: record.branchId,
        returnId: record.id,
        returnItemId: widget.item.id,
      );
      if (mounted) setState(() => _quote = quote);
    } on StateError catch (error) {
      if (mounted) setState(() => _error = (_) => error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = (s) => s.tr(
            'تعذّر تحميل معاينة التسوية',
            'Could not load reconciliation preview',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _post(HistoricalReturnCreditQuote quote) async {
    final record = widget.record;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await getIt<HistoricalReturnCreditReconciliation>().post(
        merchantId: record.merchantId,
        branchId: record.branchId,
        returnId: record.id,
        returnItemId: widget.item.id,
        previewId: quote.id,
        reason: _reason.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on StateError catch (error) {
      if (mounted) setState(() => _error = (_) => error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = (s) => s.tr(
            'تعذّر تسجيل تسوية المرتجع',
            'Could not record return reconciliation',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final quote = _quote;
    return AlertDialog(
      title: Text(
        strings.tr('تسوية تكلفة مرتجع سابق', 'Prior Return Cost Reconciliation'),
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quote != null) ...[
            Text(
              strings.tr(
                'تخفيض قيمة مخزون ${widget.item.productName} بمبلغ ${quote.localizedAmount(false)}',
                'Reduce inventory value of ${widget.item.productName} by ${quote.localizedAmount(true)}',
              ),
            ),
            Text(
              strings.tr(
                'تظهر التسوية في تقرير الأرباح بتاريخ تسجيلها.',
                'This adjustment appears in the profit report on its posting date.',
              ),
            ),
            TextField(
              controller: _reason,
              enabled: !_busy,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: strings.tr('سبب التسوية', 'Reconciliation Reason'),
              ),
            ),
          ] else if (!_busy && _error == null)
            Text(
              strings.tr(
                'لا توجد تسوية متاحة لهذا البند.',
                'No reconciliation is available for this item.',
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_error case final message?)
            Text(
              message(strings),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(strings.close),
        ),
        if (quote != null)
          FilledButton(
            onPressed: !_busy && _reason.text.trim().isNotEmpty
                ? () => _post(quote)
                : null,
            child: Text(
              strings.tr('تأكيد التسوية', 'Confirm Reconciliation'),
            ),
          ),
      ],
    );
  }
}
