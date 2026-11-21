import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../returns/domain/models/invoice_revision.dart';
import '../../../returns/domain/models/sale_price_correction.dart';
import '../../../returns/domain/repositories/invoice_revision_repository.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_item.dart';

class SalePriceCorrectionDialog extends StatefulWidget {
  const SalePriceCorrectionDialog({
    super.key,
    required this.sale,
    required this.item,
    required this.canSubmit,
    required this.requestApproval,
  });
  final SaleInvoice sale;
  final SaleItem item;
  final bool Function() canSubmit;
  final Future<String?> Function(PostingApprovalRequired) requestApproval;

  @override
  State<SalePriceCorrectionDialog> createState() =>
      _SalePriceCorrectionDialogState();
}

class _SalePriceCorrectionDialogState extends State<SalePriceCorrectionDialog> {
  final _price = TextEditingController();
  final _reason = TextEditingController();
  SalePriceCorrectionQuote? _quote;
  SalePriceCorrection? _pending;
  String? _approvalId;
  bool _busy = false;
  String? _error;

  InvoiceRevisionTarget get _target => InvoiceRevisionTarget(
    kind: InvoiceKind.sale,
    invoiceId: widget.sale.id,
    merchantId: widget.sale.merchantId,
    branchId: widget.sale.branchId,
  );

  @override
  void dispose() {
    _price.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    if (_busy || !widget.canSubmit()) return;
    late Money price;
    try {
      final currency = widget.item.unitPrice.currency;
      price = Money(
        parseQuantityInput(_price.text, scale: currency.scaleFactor).rawValue,
        currency: currency,
      );
      if (price.isNegative || price >= widget.item.unitPrice) {
        throw ArgumentError();
      }
    } on ArgumentError {
      setState(() => _error = 'أدخل سعراً صحيحاً أقل من سعر الوحدة الحالي');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _quote = null;
      _pending = null;
      _approvalId = null;
    });
    try {
      final quote = await getIt<InvoiceRevisionRepository>()
          .previewSalePriceCorrection(
            target: _target,
            itemId: widget.item.id,
            unitPrice: price,
          );
      if (mounted && widget.canSubmit()) setState(() => _quote = quote);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذرت المعاينة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final quote = _quote;
    if (_busy || quote == null || !widget.canSubmit()) return;
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'يرجى إدخال سبب التخفيض');
      return;
    }
    _pending ??= SalePriceCorrection(
      id: const Uuid().v4(),
      target: _target,
      itemId: widget.item.id,
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: reason,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = getIt<InvoiceRevisionRepository>();
      Future<void> post([String? approvalId]) async {
        await repo.correctSalePrice(_pending!, approvalId: approvalId);
      }

      try {
        await post(_approvalId);
      } on PostingApprovalRequired catch (review) {
        final approvalId = await widget.requestApproval(review);
        if (!mounted || approvalId == null || !widget.canSubmit()) return;
        _approvalId = approvalId;
        await post(approvalId);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر حفظ التخفيض: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: Text('تخفيض سعر ${widget.item.productName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _price,
                  enabled: !_busy,
                  maxLength: 24,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'سعر الوحدة الجديد',
                  ),
                  onChanged: (_) => setState(() {
                    _quote = null;
                    _pending = null;
                    _approvalId = null;
                    _error = null;
                  }),
                ),
                TextField(
                  controller: _reason,
                  enabled: !_busy,
                  maxLength: 300,
                  decoration: const InputDecoration(
                    labelText: 'سبب التخفيض (مطلوب)',
                  ),
                  onChanged: (_) {
                    _pending = null;
                    _approvalId = null;
                  },
                ),
                TextButton(
                  onPressed: _busy ? null : _preview,
                  child: const Text('معاينة التخفيض'),
                ),
                if (quote != null) ...[
                  _amount('السعر قبل', quote.originalUnitPrice),
                  _amount('السعر بعد', quote.newUnitPrice),
                  _amount('تخفيض الصافي', quote.netCredit),
                  _amount('تخفيض الضريبة', quote.taxCredit),
                  _amount('إجمالي التخفيض', quote.creditAmount),
                  _amount('المتبقي بعد التخفيض', quote.remainingAfter),
                ],
                if (_error != null)
                  Text(
                    _error!,
                    style: const TextStyle(color: AppTheme.roseDanger),
                  ),
                if (_busy) const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('تراجع'),
            ),
            ElevatedButton(
              onPressed: _busy || quote == null ? null : _submit,
              child: const Text('تأكيد التخفيض'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _amount(String label, Money amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(label)),
        Text(amount.formatArabic()),
      ],
    ),
  );
}
