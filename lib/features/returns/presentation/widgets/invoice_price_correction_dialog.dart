import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:uuid/uuid.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../parties/domain/models/money_account.dart';
import '../../../parties/domain/repositories/party_repository.dart';
import '../../domain/models/invoice_revision.dart';
import '../../domain/models/invoice_price_correction.dart';
import '../../domain/repositories/invoice_revision_repository.dart';

class InvoicePriceCorrectionDialog extends StatefulWidget {
  const InvoicePriceCorrectionDialog({
    super.key,
    required this.target,
    required this.itemId,
    required this.productName,
    required this.unitPrice,
    required this.canSubmit,
    required this.requestApproval,
  });

  final InvoiceRevisionTarget target;
  final String itemId;
  final String productName;
  final Money unitPrice;
  final bool Function() canSubmit;
  final Future<String?> Function(PostingApprovalRequired) requestApproval;

  @override
  State<InvoicePriceCorrectionDialog> createState() =>
      _InvoicePriceCorrectionDialogState();
}

class _InvoicePriceCorrectionDialogState
    extends State<InvoicePriceCorrectionDialog> {
  final _price = TextEditingController();
  final _reason = TextEditingController();
  final _installmentDateFormat = DateFormat('yyyy/MM/dd');
  InvoicePriceCorrectionQuote? _quote;
  InvoicePriceCorrection? _pending;
  String? _approvalId;
  bool _busy = false;
  bool _creditCustomerBalance = false;
  bool _creditSupplierBalance = false;
  bool _refundExcess = false;
  bool _loadingAccounts = false;
  List<MoneyAccount> _accounts = [];
  String? _refundAccountId;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _clearPreview() {
    _quote = null;
    _pending = null;
    _approvalId = null;
    _error = null;
  }

  Future<void> _loadAccounts() async {
    setState(() => _loadingAccounts = true);
    try {
      final accounts = await getIt<PartyRepository>().getMoneyAccounts(
        merchantId: widget.target.merchantId,
        branchId: widget.target.branchId,
      );
      if (!mounted) return;
      setState(() {
        _accounts = accounts
            .where(
              (account) =>
                  account.isActive &&
                  account.merchantId == widget.target.merchantId &&
                  account.branchId == widget.target.branchId &&
                  (account.type == MoneyAccountType.cash ||
                      account.type == MoneyAccountType.bank),
            )
            .toList();
        if (_accounts.isEmpty) {
          _error = 'لا توجد حسابات نقدية أو بنكية نشطة لهذا الفرع';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر تحميل الحسابات: $e');
    } finally {
      if (mounted) setState(() => _loadingAccounts = false);
    }
  }

  Future<void> _preview() async {
    if (_busy || !widget.canSubmit()) return;
    if (_refundExcess && _refundAccountId == null) {
      setState(() => _error = 'اختر حساباً لاسترداد الفرق');
      return;
    }
    late Money price;
    try {
      final currency = widget.unitPrice.currency;
      price = Money(
        parseQuantityInput(_price.text, scale: currency.scaleFactor).rawValue,
        currency: currency,
      );
      if (price.isNegative || price >= widget.unitPrice) {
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
      final repo = getIt<InvoiceRevisionRepository>();
      final quote = widget.target.kind == InvoiceKind.sale
          ? await repo.previewSalePriceCorrection(
              target: widget.target,
              itemId: widget.itemId,
              unitPrice: price,
              creditCustomerBalance: _creditCustomerBalance,
              refundAccountId: _refundExcess ? _refundAccountId : null,
            )
          : await repo.previewPurchasePriceCorrection(
              target: widget.target,
              itemId: widget.itemId,
              unitPrice: price,
              creditSupplierBalance: _creditSupplierBalance,
              refundAccountId: _refundExcess ? _refundAccountId : null,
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
    _pending ??= InvoicePriceCorrection(
      id: const Uuid().v4(),
      target: widget.target,
      itemId: widget.itemId,
      unitPrice: quote.newUnitPrice,
      previousRevisionId: quote.previousRevisionId,
      previewId: quote.previewId,
      reason: reason,
      creditCustomerBalance: _creditCustomerBalance,
      creditSupplierBalance: _creditSupplierBalance,
      refundAccountId: _refundExcess ? _refundAccountId : null,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = getIt<InvoiceRevisionRepository>();
      Future<void> post([String? approvalId]) async {
        if (widget.target.kind == InvoiceKind.sale) {
          await repo.correctSalePrice(_pending!, approvalId: approvalId);
        } else {
          await repo.correctPurchasePrice(_pending!, approvalId: approvalId);
        }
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
          title: Text('تخفيض سعر ${widget.productName}'),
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
                if (widget.target.kind == InvoiceKind.sale) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('إضافة الفرق إلى حساب العميل'),
                    value: _creditCustomerBalance,
                    onChanged: _busy
                        ? null
                        : (value) {
                            setState(() {
                              _creditCustomerBalance = value ?? false;
                              if (_creditCustomerBalance) {
                                _refundExcess = false;
                                _refundAccountId = null;
                              }
                              _clearPreview();
                            });
                          },
                  ),
                ],
                if (widget.target.kind == InvoiceKind.purchase)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('إضافة الفرق إلى حساب المورد'),
                    value: _creditSupplierBalance,
                    onChanged: _busy
                        ? null
                        : (value) {
                            setState(() {
                              _creditSupplierBalance = value ?? false;
                              if (_creditSupplierBalance) {
                                _refundExcess = false;
                                _refundAccountId = null;
                              }
                              _clearPreview();
                            });
                          },
                  ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    widget.target.kind == InvoiceKind.sale
                        ? 'استرداد الفرق من حساب نقدي أو بنكي'
                        : 'استرداد الفرق من المورد',
                  ),
                  value: _refundExcess,
                  onChanged: _busy || _loadingAccounts
                      ? null
                      : (value) async {
                          setState(() {
                            _refundExcess = value ?? false;
                            if (_refundExcess) _creditCustomerBalance = false;
                            if (_refundExcess) _creditSupplierBalance = false;
                            if (!_refundExcess) _refundAccountId = null;
                            _clearPreview();
                          });
                          if (_refundExcess) {
                            await _loadAccounts();
                          }
                        },
                ),
                if (_refundExcess)
                  _loadingAccounts
                      ? const Center(child: CircularProgressIndicator())
                      : DropdownButtonFormField<String>(
                          initialValue: _refundAccountId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: widget.target.kind == InvoiceKind.sale
                                ? 'حساب الاسترداد'
                                : 'حساب الاستلام',
                          ),
                          items: _accounts
                              .map(
                                (account) => DropdownMenuItem(
                                  value: account.id,
                                  child: Text(
                                    '${account.name} (${account.type.arabicName})',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: _busy
                              ? null
                              : (value) {
                                  setState(() {
                                    _refundAccountId = value;
                                    _clearPreview();
                                  });
                                },
                        ),
                TextButton(
                  onPressed: _busy || _loadingAccounts ? null : _preview,
                  child: const Text('معاينة التخفيض'),
                ),
                if (quote != null) ...[
                  _amount('السعر قبل', quote.originalUnitPrice),
                  _amount('السعر بعد', quote.newUnitPrice),
                  _amount('تخفيض الصافي', quote.netCredit),
                  _amount('تخفيض الضريبة', quote.taxCredit),
                  _amount('إجمالي التخفيض', quote.creditAmount),
                  if (widget.target.kind == InvoiceKind.sale) ...[
                    _amount(
                      'تخفيض المبلغ المتبقي',
                      quote.creditAmount -
                          quote.customerBalanceCredit -
                          quote.refundAmount,
                    ),
                    if (_refundExcess)
                      _amount(
                        'المسترد من ${quote.refundAccountName ?? 'الحساب المختار'}',
                        quote.refundAmount,
                      ),
                    if (quote.customerBalanceCredit.isPositive)
                      _amount(
                        'المضاف إلى حساب العميل',
                        quote.customerBalanceCredit,
                      ),
                  ],
                  if (widget.target.kind == InvoiceKind.purchase) ...[
                    _amount(
                      'تخفيض المبلغ المتبقي',
                      quote.creditAmount -
                          quote.supplierBalanceCredit -
                          quote.refundAmount,
                    ),
                    if (_refundExcess)
                      _amount(
                        'المستلم في ${quote.refundAccountName ?? 'الحساب المختار'}',
                        quote.refundAmount,
                      ),
                    if (quote.supplierBalanceCredit.isPositive)
                      _amount(
                        'المضاف إلى حساب المورد',
                        quote.supplierBalanceCredit,
                      ),
                  ],
                  _amount('المتبقي بعد التخفيض', quote.remainingAfter),
                  if (quote.soldCostPriceCredit case final soldCost?
                      when soldCost.isPositive) ...[
                    _amount(
                      'تخفيض قيمة المخزون المتبقي',
                      quote.inventoryPriceCredit!,
                    ),
                    _amount('تخفيض تكلفة البضاعة المباعة', soldCost),
                  ],
                  if (quote.installmentAdjustments.isNotEmpty) ...[
                    const Divider(),
                    Text(
                      'الأقساط المتأثرة',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    for (final installment in quote.installmentAdjustments) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'استحقاق ${_installmentDateFormat.format(installment.dueDate)}',
                        ),
                      ),
                      _amount('المتبقي قبل', installment.previousOutstanding),
                      _amount('المتبقي بعد', installment.remainingAfter),
                    ],
                  ],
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
