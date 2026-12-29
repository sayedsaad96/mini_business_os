import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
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
  String Function(AppStrings)? _error;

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
          _error = (s) => s.tr(
            'لا توجد حسابات نقدية أو بنكية نشطة لهذا الفرع',
            'No active cash or bank accounts in this branch',
          );
        }
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = (s) => s.tr(
            'تعذر تحميل الحسابات: $e',
            'Failed to load accounts: $e',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingAccounts = false);
    }
  }

  Future<void> _preview() async {
    if (_busy || !widget.canSubmit()) return;
    if (_refundExcess && _refundAccountId == null) {
      setState(
        () => _error = (s) => s.tr(
          'اختر حساباً لاسترداد الفرق',
          'Select an account to refund the difference',
        ),
      );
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
      setState(
        () => _error = (s) => s.tr(
          'أدخل سعراً صحيحاً أقل من سعر الوحدة الحالي',
          'Enter a valid price lower than the current unit price',
        ),
      );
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
      if (mounted) {
        setState(
          () => _error = (s) => s.tr('تعذرت المعاينة: $e', 'Preview failed: $e'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final quote = _quote;
    if (_busy || quote == null || !widget.canSubmit()) return;
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(
        () => _error = (s) => s.tr(
          'يرجى إدخال سبب التخفيض',
          'Please enter the reduction reason',
        ),
      );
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
      if (mounted) {
        setState(
          () => _error = (s) => s.tr(
            'تعذر حفظ التخفيض: $e',
            'Failed to save reduction: $e',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final quote = _quote;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
          title: Text(
            strings.tr(
              'تخفيض سعر ${widget.productName}',
              'Reduce Price: ${widget.productName}',
            ),
          ),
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
                  decoration: InputDecoration(
                    labelText: strings.tr('سعر الوحدة الجديد', 'New Unit Price'),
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
                  decoration: InputDecoration(
                    labelText: strings.tr(
                      'سبب التخفيض (مطلوب)',
                      'Reduction Reason (Required)',
                    ),
                  ),
                  onChanged: (_) {
                    _pending = null;
                    _approvalId = null;
                  },
                ),
                if (widget.target.kind == InvoiceKind.sale) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      strings.tr(
                        'إضافة الفرق إلى حساب العميل',
                        'Credit difference to customer account',
                      ),
                    ),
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
                    title: Text(
                      strings.tr(
                        'إضافة الفرق إلى حساب المورد',
                        'Credit difference to supplier account',
                      ),
                    ),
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
                        ? strings.tr(
                            'استرداد الفرق من حساب نقدي أو بنكي',
                            'Refund difference from cash or bank account',
                          )
                        : strings.tr(
                            'استرداد الفرق من المورد',
                            'Receive refund from supplier',
                          ),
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
                                ? strings.tr('حساب الاسترداد', 'Refund Account')
                                : strings.tr('حساب الاستلام', 'Receiving Account'),
                          ),
                          items: _accounts
                              .map(
                                (account) => DropdownMenuItem(
                                  value: account.id,
                                  child: Text(
                                    '${account.name} (${account.type.localizedName(strings.isEnglish)})',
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
                  child: Text(strings.tr('معاينة التخفيض', 'Preview Reduction')),
                ),
                if (quote != null) ...[
                  _amount(
                    strings,
                    strings.tr('السعر قبل', 'Price Before'),
                    quote.originalUnitPrice,
                  ),
                  _amount(
                    strings,
                    strings.tr('السعر بعد', 'Price After'),
                    quote.newUnitPrice,
                  ),
                  _amount(
                    strings,
                    strings.tr('تخفيض الصافي', 'Net Reduction'),
                    quote.netCredit,
                  ),
                  _amount(
                    strings,
                    strings.tr('تخفيض الضريبة', 'Tax Reduction'),
                    quote.taxCredit,
                  ),
                  _amount(
                    strings,
                    strings.tr('إجمالي التخفيض', 'Total Reduction'),
                    quote.creditAmount,
                  ),
                  if (widget.target.kind == InvoiceKind.sale) ...[
                    _amount(
                      strings,
                      strings.tr(
                        'تخفيض المبلغ المتبقي',
                        'Remaining Balance Reduction',
                      ),
                      quote.creditAmount -
                          quote.customerBalanceCredit -
                          quote.refundAmount,
                    ),
                    if (_refundExcess)
                      _amount(
                        strings,
                        strings.tr(
                          'المسترد من ${quote.refundAccountName ?? 'الحساب المختار'}',
                          'Refunded from ${quote.refundAccountName ?? 'selected account'}',
                        ),
                        quote.refundAmount,
                      ),
                    if (quote.customerBalanceCredit.isPositive)
                      _amount(
                        strings,
                        strings.tr(
                          'المضاف إلى حساب العميل',
                          'Credited to customer account',
                        ),
                        quote.customerBalanceCredit,
                      ),
                  ],
                  if (widget.target.kind == InvoiceKind.purchase) ...[
                    _amount(
                      strings,
                      strings.tr(
                        'تخفيض المبلغ المتبقي',
                        'Remaining Balance Reduction',
                      ),
                      quote.creditAmount -
                          quote.supplierBalanceCredit -
                          quote.refundAmount,
                    ),
                    if (_refundExcess)
                      _amount(
                        strings,
                        strings.tr(
                          'المستلم في ${quote.refundAccountName ?? 'الحساب المختار'}',
                          'Received in ${quote.refundAccountName ?? 'selected account'}',
                        ),
                        quote.refundAmount,
                      ),
                    if (quote.supplierBalanceCredit.isPositive)
                      _amount(
                        strings,
                        strings.tr(
                          'المضاف إلى حساب المورد',
                          'Credited to supplier account',
                        ),
                        quote.supplierBalanceCredit,
                      ),
                  ],
                  _amount(
                    strings,
                    strings.tr('المتبقي بعد التخفيض', 'Remaining After Reduction'),
                    quote.remainingAfter,
                  ),
                  if (quote.soldCostPriceCredit case final soldCost?
                      when soldCost.isPositive) ...[
                    _amount(
                      strings,
                      strings.tr(
                        'تخفيض قيمة المخزون المتبقي',
                        'Remaining Inventory Value Reduction',
                      ),
                      quote.inventoryPriceCredit!,
                    ),
                    _amount(
                      strings,
                      strings.tr('تخفيض تكلفة البضاعة المباعة', 'COGS Reduction'),
                      soldCost,
                    ),
                  ],
                  if (quote.installmentAdjustments.isNotEmpty) ...[
                    const Divider(),
                    Text(
                      strings.tr('الأقساط المتأثرة', 'Affected Installments'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    for (final installment in quote.installmentAdjustments) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          strings.tr(
                            'استحقاق ${strings.formatDate(installment.dueDate)}',
                            'Due ${strings.formatDate(installment.dueDate)}',
                          ),
                        ),
                      ),
                      _amount(
                        strings,
                        strings.tr('المتبقي قبل', 'Remaining Before'),
                        installment.previousOutstanding,
                      ),
                      _amount(
                        strings,
                        strings.tr('المتبقي بعد', 'Remaining After'),
                        installment.remainingAfter,
                      ),
                    ],
                  ],
                ],
                if (_error != null)
                  Text(
                    _error!(strings),
                    style: TextStyle(color: semantic.danger),
                  ),
                if (_busy) const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: _busy || quote == null ? null : _submit,
              child: Text(strings.tr('تأكيد التخفيض', 'Confirm Reduction')),
            ),
          ],
      ),
    );
  }

  Widget _amount(AppStrings strings, String label, Money amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(label)),
        Text(strings.formatMoney(amount)),
      ],
    ),
  );
}
