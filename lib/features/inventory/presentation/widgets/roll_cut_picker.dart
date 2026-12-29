import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../commercial/presentation/feature_gate.dart';
import '../../domain/services/roll_allocation.dart';

class RollCutPicker extends StatelessWidget {
  const RollCutPicker({
    super.key,
    required this.productId,
    required this.length,
    required this.editable,
    required this.selected,
    required this.onSelect,
    required this.reserved,
  });
  final String productId;
  final bool editable;
  final Quantity length;
  final RollSelection? selected;
  final Set<String> reserved;
  final ValueChanged<RollSelection> onSelect;

  @override
  Widget build(BuildContext context) => FeatureGate(
    feature: ValueFeature.verticalTools,
    capability: AppCapability.createSale,
    builder: (context, scope) =>
        _RollButton(key: ValueKey(productId), scope: scope, line: this),
  );
}

class _RollButton extends StatefulWidget {
  const _RollButton({super.key, required this.scope, required this.line});
  final CommercialScope scope;
  final RollCutPicker line;
  @override
  State<_RollButton> createState() => _RollButtonState();
}

class _RollButtonState extends State<_RollButton> {
  late final service = RollAllocation(widget.scope);
  late final enrolled = service.enrolled(widget.line.productId);

  Future<void> open() async {
    final line = widget.line;
    try {
      final p = await service.forSale(line.productId);
      if (!mounted || p == null) {
        return;
      }
      if (!p.balanced) {
        throw StateError('Count needed');
      }
      final choice = await showDialog<RollSelection>(
        context: context,
        builder: (_) => CutDialog(
          service: service,
          position: p,
          editable: line.editable,
          length: line.length.rescaleExact(p.scale),
          reserved: line.reserved,
        ),
      );
      if (choice != null && mounted) {
        await widget.scope.require(
          ValueFeature.verticalTools,
          AppCapability.createSale,
        );
        if (mounted) {
          line.onSelect(choice);
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'راجع جرد اللفات والكمية وصلاحية القص',
                'Check roll count, quantity and permission',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: enrolled,
    builder: (context, snapshot) {
      if (snapshot.data != true) {
        return const SizedBox.shrink();
      }
      final selected = widget.line.selected;
      return TextButton(
        onPressed: open,
        child: Text(
          selected == null
              ? context.tr('اختيار لفة للقص', 'Choose roll')
              : context.tr(
                  'لفة ${selected.barcode}',
                  'Roll ${selected.barcode}',
                ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      );
    },
  );
}

class CutDialog extends StatefulWidget {
  const CutDialog({
    super.key,
    required this.service,
    required this.position,
    required this.length,
    this.editable = true,
    this.reserved = const {},
  });
  final RollAllocation service;
  final RollPosition position;
  final bool editable;
  final Quantity length;
  final Set<String> reserved;
  @override
  State<CutDialog> createState() => _CutDialogState();
}

class _CutDialogState extends State<CutDialog> {
  String? color, shade, barcode;
  int? width;
  bool saving = false;
  late Quantity? length = widget.length;
  void changeLength(String value) {
    Quantity? parsed;
    try {
      final input = parseQuantityInput(value, scale: widget.position.scale);
      if (input.isPositive) {
        parsed = input;
      }
    } on ArgumentError {
      parsed = null;
    }
    setState(() => length = parsed);
  }

  Widget filter<T extends Object>(
    String label,
    Iterable<T> options,
    T? value,
    ValueChanged<T?> onChanged,
  ) => DropdownButtonFormField<T>(
    decoration: InputDecoration(labelText: label),
    initialValue: value,
    isExpanded: true,
    items: [
      DropdownMenuItem<T>(child: Text(context.tr('الكل', 'Any'))),
      for (final option in options.toSet())
        DropdownMenuItem<T>(
          value: option,
          child: Text(option.toString(), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => setState(() => onChanged(v)),
  );

  Future<void> reject(CutConstraints constraints) async {
    setState(() => saving = true);
    try {
      await widget.service.reject(
        widget.position.productId,
        length!,
        constraints,
      );
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('راجع أطوال اللفات الحالية', 'Check current lengths'),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.position;
    final available = p.rolls
        .where((r) => !widget.reserved.contains(r.id))
        .toList();
    final constraints = CutConstraints(
      color: color,
      shade: shade,
      widthMm: width,
      barcode: barcode,
      thresholdRaw: p.thresholdRaw,
    );
    final requestedLength = length;
    final proposal = requestedLength == null
        ? const CutProposal(null, 0, 0, 0)
        : proposeCut(requestedLength, available, constraints);
    final best = proposal.roll;
    String metres(int raw) => Quantity(raw, scale: p.scale).toDisplayString();
    final requested = requestedLength == null
        ? "—"
        : metres(requestedLength.rawValue);
    final max = metres(proposal.longestRaw);
    final limit = metres(p.thresholdRaw);
    final remainder = metres(proposal.remainderRaw);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      title: Text(p.name),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr(
                  'قطعة متصلة $requested م · حد الهدر $limit م',
                  'Continuous cut $requested m · Waste threshold $limit m',
                ),
              ),
              if (widget.editable)
                TextFormField(
                  initialValue: metres(widget.length.rawValue),
                  onChanged: changeLength,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'الطول المطلوب بالمتر',
                      'Required metres',
                    ),
                    errorText: length == null
                        ? context.tr(
                            'أدخل طولًا موجبًا بدقة الوحدة',
                            'Enter a positive measurable length',
                          )
                        : null,
                  ),
                ),
              filter(
                context.tr('اللون', 'Color'),
                available.map((r) => r.color),
                color,
                (v) => color = v,
              ),
              filter(
                context.tr('درجة الصبغة', 'Shade'),
                available.map((r) => r.shade),
                shade,
                (v) => shade = v,
              ),
              filter(
                context.tr('العرض بالملليمتر', 'Width (mm)'),
                available.map((r) => r.widthMm),
                width,
                (v) => width = v,
              ),
              TextField(
                decoration: InputDecoration(
                  labelText: context.tr(
                    'باركود محدد (اختياري)',
                    'Specific barcode (optional)',
                  ),
                ),
                onChanged: (v) => setState(
                  () => barcode = v.trim().isEmpty ? null : v.trim(),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr(
                  'أطول قطعة متاحة $max م',
                  'Longest available $max m',
                ),
              ),
              if (best != null) ...[
                Text(
                  '${best.barcode} · ${metres(best.remainingRaw)} ${context.tr("م", "m")} · ${best.location}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text('${best.color} · ${best.shade} · ${best.widthMm} mm'),
                Text(
                  proposal.wasteRaw > 0
                      ? context.tr(
                          'باقٍ معزول كهدر $remainder م',
                          'Quarantined waste $remainder m',
                        )
                      : context.tr(
                          'باقٍ قابل للبيع $remainder م',
                          'Sellable remainder $remainder m',
                        ),
                ),
              ] else
                Text(
                  context.tr(
                    'لا توجد لفة مطابقة تكفي للطلب.',
                    'No matching roll can cover this length.',
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                context.tr(
                  'لا تقص قبل نجاح الفاتورة. بموافقة العميل على قطع منفصلة، اختر لفة ثم أضف الصنف مرة أخرى لكل قطعة.',
                  'Cut only after posting. For agreed separate pieces, choose a roll and add the product again for each piece.',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text(context.tr('إلغاء', 'Cancel')),
        ),
        if (best != null)
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, p.select(best, requestedLength!)),
            child: Text(context.tr('اختيار اللفة', 'Select roll')),
          )
        else if (proposal.longestRaw > 0 &&
            barcode == null &&
            widget.reserved.isEmpty)
          OutlinedButton(
            onPressed: saving ? null : () => reject(constraints),
            child: Text(
              context.tr('تسجيل رفض لطول غير متاح', 'Record length rejection'),
            ),
          ),
      ],
    );
  }
}
