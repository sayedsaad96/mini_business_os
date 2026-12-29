import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/money/money.dart';
import '../../../../core/money/money_input.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../domain/services/replacement_pricing.dart';

class ReplacementPricingScreen extends StatefulWidget {
  const ReplacementPricingScreen({super.key, required this.scope});
  final CommercialScope scope;
  @override
  State<ReplacementPricingScreen> createState() =>
      _ReplacementPricingScreenState();
}

class _ReplacementPricingScreenState extends State<ReplacementPricingScreen> {
  final _price = TextEditingController();
  final _pack = TextEditingController(text: '1');
  final _margin = TextEditingController(text: '20');
  final _discount = TextEditingController(text: '0');
  final _freight = TextEditingController(text: '0');
  final _observed = TextEditingController(
    text: DateTime.now().toUtc().toIso8601String().substring(0, 10),
  );
  final _expires = TextEditingController(
    text: DateTime.now()
        .toUtc()
        .add(const Duration(days: 30))
        .toIso8601String()
        .substring(0, 10),
  );
  final _maxAge = TextEditingController(text: '30');
  String? _product, _supplier, _message;
  bool _busy = false;
  List<PricePreview> _preview = [];

  @override
  void dispose() {
    _price.dispose();
    _pack.dispose();
    _margin.dispose();
    _discount.dispose();
    _freight.dispose();
    _observed.dispose();
    _expires.dispose();
    _maxAge.dispose();
    super.dispose();
  }

  String _money(int value) =>
      context.formatMoney(Money(value), includeCurrency: false);
  int _amount(String value) => parseOptionalNonNegativeMoney(value)!.minorUnits;

  DateTime _date(String raw) {
    final date = DateTime.parse('${raw.trim()}T00:00:00Z');
    if (date.toIso8601String().substring(0, 10) != raw.trim()) {
      throw const FormatException();
    }
    return date;
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final scope = widget.scope;
      final merchant = await (scope.db.select(
        scope.db.merchants,
      )..where((m) => m.id.equals(scope.merchantId))).getSingle();
      await ReplacementPricing(scope).saveQuote(
        ReplacementQuote.manual(
          id: const Uuid().v4(),
          productId: _product!,
          supplierId: _supplier!,
          packPriceMinor: _amount(_price.text),
          packSize: int.parse(_pack.text),
          discountMinor: _amount(_discount.text),
          freightMinor: _amount(_freight.text),
          observedAt: _date(_observed.text),
          expiresAt: _date(_expires.text),
          currency: merchant.currency,
        ),
      );
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تم حفظ عرض المورد.',
            'Supplier quote saved.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر الحفظ. تحقق من الصنف والمورد والسعر والعبوة.',
            'Could not save. Check the product, supplier, price and pack.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _saveMaxAge() async {
    setState(() => _busy = true);
    try {
      final id = _supplier!;
      final days = int.parse(_maxAge.text);
      if (days < 1 || days > 3650) {
        throw ArgumentError('Invalid age');
      }
      final scope = widget.scope;
      await scope.require(
        ValueFeature.replacementCost,
        AppCapability.viewProfitReports,
      );
      await scope.require(
        ValueFeature.replacementCost,
        AppCapability.manageProducts,
      );
      final existing =
          await scope.read('supplier_terms', id) ?? <String, dynamic>{};
      await scope.put('supplier_terms', id, {
        ...existing,
        'supplier_id': id,
        'quote_max_age_days': days,
      });
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تم حفظ عمر العرض المقبول.',
            'Quote age limit saved.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر حفظ المدة.',
            'Could not save age limit.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _loadPreview() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await ReplacementPricing(widget.scope)
          .preview(_amount(_margin.text));
      if (mounted) {
        setState(() {
          _preview = result;
          if (result.isEmpty) {
            _message = context.tr(
              'نحتاج سعر مورد حديثاً.',
              'A recent supplier price is needed.',
            );
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذرت المعاينة. تحقق من الهامش والصلاحيات.',
            'Preview failed. Check the margin and permissions.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _approve(PricePreview item) async {
    setState(() => _busy = true);
    try {
      final ok = await ReplacementPricing(widget.scope).approve(item);
      if (mounted) {
        setState(() {
          _preview.remove(item);
          _message = ok
              ? context.tr('تم اعتماد السعر.', 'Price approved.')
              : context.tr(
                  'تغيّر الصنف. أعد المعاينة.',
                  'Product changed. Preview again.',
                );
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr(
            'تعذر اعتماد السعر.',
            'Could not approve price.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _approveAll() async {
    final items = List.of(_preview);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          c.tr(
            'اعتماد أسعار ${items.length} أصناف؟',
            'Approve ${items.length} prices?',
          ),
        ),
        content: Text(
          c.tr(
            'سيُستبعد أي صنف تغيّر بعد المعاينة.',
            'Any item changed since preview will be skipped.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(c.tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(c.tr('اعتماد', 'Approve')),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) {
      return;
    }
    setState(() => _busy = true);
    var count = 0;
    try {
      for (final item in items) {
        if (!mounted) {
          break;
        }
        if (await ReplacementPricing(widget.scope).approve(item)) {
          count++;
        }
      }
    } catch (_) {
      // Each committed line has its own reversible audit entry.
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _preview = [];
          _message = context.tr(
            'تم اعتماد $count من ${items.length}. أعد المعاينة لمراجعة الباقي.',
            'Approved $count of ${items.length}. Preview again to review any conflicts.',
          );
        });
      }
    }
  }

  Future<void> _undo(String id) async {
    setState(() => _busy = true);
    try {
      final ok = await ReplacementPricing(widget.scope).undo(id);
      if (mounted) {
        setState(
          () => _message = ok
              ? context.tr(
                  'تم التراجع بتغيير مسجل.',
                  'Undo recorded as a new change.',
                )
              : context.tr(
                  'تغيّر السعر. لا يمكن التراجع تلقائياً.',
                  'Price changed. Cannot undo automatically.',
                ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = context.tr('تعذر التراجع.', 'Could not undo.'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('أسعار التوريد', 'Replacement prices')),
      ),
      body: FutureBuilder(
        future: () async {
          await scope.require(
            ValueFeature.replacementCost,
            AppCapability.viewProfitReports,
          );
          await scope.require(
            ValueFeature.replacementCost,
            AppCapability.manageProducts,
          );
          final products =
              await (scope.db.select(scope.db.products)..where(
                    (p) =>
                        p.merchantId.equals(scope.merchantId) &
                        p.branchId.equals(scope.branchId) &
                        p.isActive.equals(true),
                  ))
                  .get();
          final suppliers =
              await (scope.db.select(scope.db.suppliers)..where(
                    (s) =>
                        s.merchantId.equals(scope.merchantId) &
                        s.branchId.equals(scope.branchId) &
                        s.isActive.equals(true),
                  ))
                  .get();
          final changes = await scope.rows('price_changes');
          return (products: products, suppliers: suppliers, changes: changes);
        }(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text(
                context.tr('لا تتوفر الصلاحية.', 'Access unavailable.'),
              ),
            );
          }
          final data = snapshot.data;
          if (data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                context.tr(
                  'أدخل سعراً صافياً قبل الضريبة بعملة المتجر. العبوة بعدد وحدات الصنف الأساسية.',
                  'Enter a net pre-tax pack price in store currency. Pack size counts base units.',
                ),
              ),
              DropdownButton<String>(
                value: _product,
                hint: Text(context.tr('الصنف', 'Product')),
                isExpanded: true,
                items: [
                  for (final p in data.products)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) => setState(() => _product = v),
              ),
              DropdownButton<String>(
                value: _supplier,
                hint: Text(context.tr('المورد', 'Supplier')),
                isExpanded: true,
                items: [
                  for (final s in data.suppliers)
                    DropdownMenuItem(value: s.id, child: Text(s.name)),
                ],
                onChanged: (v) => setState(() => _supplier = v),
              ),
              TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('سعر العبوة الصافي', 'Net pack price'),
                ),
              ),
              TextField(
                controller: _pack,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'عدد الوحدات الأساسية في العبوة',
                    'Base units per pack',
                  ),
                ),
              ),
              TextField(
                controller: _discount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('خصم العبوة', 'Pack discount'),
                ),
              ),
              TextField(
                controller: _freight,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('النقل للعبوة', 'Freight per pack'),
                ),
              ),
              TextField(
                controller: _observed,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'تاريخ العرض YYYY-MM-DD',
                    'Quote date YYYY-MM-DD',
                  ),
                ),
              ),
              TextField(
                controller: _expires,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'تاريخ انتهاء العرض YYYY-MM-DD (بداية اليوم)',
                    'Expiry date YYYY-MM-DD (start of day)',
                  ),
                ),
              ),
              FilledButton(
                onPressed: _busy || _product == null || _supplier == null
                    ? null
                    : _save,
                child: Text(
                  context.tr('حفظ عرض المورد', 'Save supplier quote'),
                ),
              ),
              TextField(
                controller: _maxAge,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'الحد الأقصى لعمر عرض المورد بالأيام',
                    'Maximum quote age in days for this supplier',
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: _busy || _supplier == null ? null : _saveMaxAge,
                child: Text(
                  context.tr('حفظ المدة للمورد', 'Save supplier age limit'),
                ),
              ),
              TextField(
                controller: _margin,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'هامش البيع المستهدف (%)',
                    'Target margin (%)',
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _loadPreview,
                child: Text(context.tr('معاينة الأسعار', 'Preview prices')),
              ),
              if (_message != null) Text(_message!),
              if (_preview.length > 1)
                OutlinedButton(
                  onPressed: _busy ? null : _approveAll,
                  child: Text(
                    context.tr(
                      'اعتماد الأسعار المعروضة',
                      'Approve all displayed prices',
                    ),
                  ),
                ),
              for (final item in _preview)
                ListTile(
                  title: Text(
                    '${item.name} · ${item.quote?.source == "manual" ? context.tr("عرض", "Quote") : context.tr("شراء", "Purchase")} · ${item.quote?.observedAt.toLocal().toString().split(" ").first}',
                  ),
                  subtitle: Text(
                    context.tr(
                      'قبل: ${_money(item.oldPriceMinor)} ← بعد: ${_money(item.newPriceMinor)}\nتكلفة المخزون: ${_money(item.historicalCostMinor ?? 0)} · تكلفة التعويض: ${_money(item.quote?.unitCostMinor ?? 0)}\nفرق تكلفة المخزون: ${_money((item.currentNetMinor ?? item.oldPriceMinor) - (item.historicalCostMinor ?? 0))} · فرق التعويض: ${_money((item.currentNetMinor ?? item.oldPriceMinor) - (item.quote?.unitCostMinor ?? 0))}',
                      'Before: ${_money(item.oldPriceMinor)} → After: ${_money(item.newPriceMinor)}\nInventory cost: ${_money(item.historicalCostMinor ?? 0)} · Replacement cost: ${_money(item.quote?.unitCostMinor ?? 0)}\nMargin against inventory cost: ${_money((item.currentNetMinor ?? item.oldPriceMinor) - (item.historicalCostMinor ?? 0))} · Replacement gap: ${_money((item.currentNetMinor ?? item.oldPriceMinor) - (item.quote?.unitCostMinor ?? 0))}',
                    ),
                  ),
                  trailing: TextButton(
                    onPressed: _busy ? null : () => _approve(item),
                    child: Text(context.tr('اعتماد', 'Approve')),
                  ),
                ),
              Text(context.tr('سجل تغييرات الأسعار', 'Price change history')),
              for (final change in data.changes.reversed)
                ListTile(
                  title: Text(
                    '${change['product_name'] ?? change['product_id']}',
                  ),
                  subtitle: Text(
                    '${_money(change['old_price_minor'] as int)} → ${_money(change['new_price_minor'] as int)} · ${change['created_at']}',
                  ),
                  trailing: change['undo_of'] != null
                      ? null
                      : TextButton(
                          onPressed: _busy
                              ? null
                              : () => _undo(change['id'] as String),
                          child: Text(context.tr('تراجع', 'Undo')),
                        ),
                ),
            ],
          );
        },
      ),
    );
  }
}
