import 'package:material_ui/material_ui.dart';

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
  String? _error;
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
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر تحميل معاينة التسوية');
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
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر تسجيل تسوية المرتجع');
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
    final quote = _quote;
    return AlertDialog(
      title: const Text('تسوية تكلفة مرتجع سابق'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quote != null) ...[
            Text(
              'تخفيض قيمة مخزون ${widget.item.productName} بمبلغ ${quote.formattedAmount}',
            ),
            const Text('تظهر التسوية في تقرير الأرباح بتاريخ تسجيلها.'),
            TextField(
              controller: _reason,
              enabled: !_busy,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'سبب التسوية'),
            ),
          ] else if (!_busy && _error == null)
            const Text('لا توجد تسوية متاحة لهذا البند.'),
          if (_busy) const LinearProgressIndicator(),
          if (_error case final message?)
            Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
        if (quote != null)
          FilledButton(
            onPressed: !_busy && _reason.text.trim().isNotEmpty
                ? () => _post(quote)
                : null,
            child: const Text('تأكيد التسوية'),
          ),
      ],
    );
  }
}
