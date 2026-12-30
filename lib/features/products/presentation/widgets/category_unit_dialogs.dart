import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../domain/models/category.dart';
import '../../domain/models/unit.dart';

Future<({String name, String? description})?> showCategoryEditorDialog(
  BuildContext context, {
  Category? initial,
}) {
  return showDialog<({String name, String? description})>(
    context: context,
    builder: (_) => _CategoryEditorDialog(initial: initial),
  );
}

class _CategoryEditorDialog extends StatefulWidget {
  const _CategoryEditorDialog({this.initial});

  final Category? initial;

  @override
  State<_CategoryEditorDialog> createState() => _CategoryEditorDialogState();
}

class _CategoryEditorDialogState extends State<_CategoryEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.initial?.name ?? '',
  );
  late final _descController = TextEditingController(
    text: widget.initial?.description ?? '',
  );

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final desc = _descController.text.trim();
    Navigator.of(context).pop((
      name: _nameController.text.trim(),
      description: desc.isEmpty ? null : desc,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initial != null;
    return AlertDialog(
      title: Text(
        isEdit
            ? context.tr('تعديل التصنيف', 'Edit Category')
            : context.tr('إضافة تصنيف جديد', 'Add New Category'),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('category-name-field'),
                controller: _nameController,
                autofocus: true,
                maxLength: 100,
                decoration: InputDecoration(
                  labelText: context.tr('اسم التصنيف *', 'Category Name *'),
                  prefixIcon: const Icon(AppIcons.category),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return context.tr(
                      'يرجى إدخال اسم التصنيف',
                      'Please enter the category name',
                    );
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                key: const Key('category-desc-field'),
                controller: _descController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'وصف مختصر (اختياري)',
                    'Short Description (optional)',
                  ),
                  prefixIcon: const Icon(AppIcons.note),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          key: const Key('category-save-button'),
          onPressed: _submit,
          child: Text(context.l10n.save),
        ),
      ],
    );
  }
}

Future<({String name, String symbol, int scale})?> showUnitEditorDialog(
  BuildContext context, {
  Unit? initial,
  bool canChangeScale = true,
}) {
  return showDialog<({String name, String symbol, int scale})>(
    context: context,
    builder: (_) =>
        _UnitEditorDialog(initial: initial, canChangeScale: canChangeScale),
  );
}

class _UnitEditorDialog extends StatefulWidget {
  const _UnitEditorDialog({this.initial, required this.canChangeScale});

  final Unit? initial;
  final bool canChangeScale;

  @override
  State<_UnitEditorDialog> createState() => _UnitEditorDialogState();
}

class _UnitEditorDialogState extends State<_UnitEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.initial?.name ?? '',
  );
  late final _symbolController = TextEditingController(
    text: widget.initial?.symbol ?? '',
  );
  late int _scale = widget.initial != null && widget.initial!.scale > 1
      ? widget.initial!.scale
      : 1;

  @override
  void dispose() {
    _nameController.dispose();
    _symbolController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop((
      name: _nameController.text.trim(),
      symbol: _symbolController.text.trim(),
      scale: _scale,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initial != null;
    final semantic = AppSemanticColors.of(context);
    final isFractional = _scale > 1;
    final fractionalValue =
        widget.initial != null && widget.initial!.scale > 1
            ? widget.initial!.scale
            : 1000;

    return AlertDialog(
      title: Text(
        isEdit
            ? context.tr('تعديل وحدة القياس', 'Edit Unit')
            : context.tr('إضافة وحدة قياس جديدة', 'Add New Unit'),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('unit-name-field'),
                controller: _nameController,
                autofocus: true,
                maxLength: 50,
                decoration: InputDecoration(
                  labelText: context.tr('اسم الوحدة *', 'Unit Name *'),
                  hintText: context.tr(
                    'مثال: قطعة، متر، كيلو، لفة',
                    'e.g., Piece, Meter, Kg, Roll',
                  ),
                  prefixIcon: const Icon(AppIcons.straighten),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return context.tr(
                      'يرجى إدخال اسم الوحدة',
                      'Please enter the unit name',
                    );
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                key: const Key('unit-symbol-field'),
                controller: _symbolController,
                maxLength: 20,
                decoration: InputDecoration(
                  labelText: context.tr('الرمز المختصر *', 'Short Symbol *'),
                  hintText: context.tr(
                    'مثال: قطعة، م، كجم',
                    'e.g., pc, m, kg',
                  ),
                  prefixIcon: const Icon(AppIcons.tag),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return context.tr(
                      'يرجى إدخال رمز الوحدة',
                      'Please enter the unit symbol',
                    );
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                context.tr('نوع القياس', 'Measurement Type'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: semantic.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  ChoiceChip(
                    key: const Key('unit-scale-whole'),
                    label: Text(
                      context.tr('صحيحة (1، 2)', 'Whole (1, 2)'),
                    ),
                    selected: !isFractional,
                    onSelected: widget.canChangeScale
                        ? (selected) {
                            if (selected) setState(() => _scale = 1);
                          }
                        : null,
                  ),
                  ChoiceChip(
                    key: const Key('unit-scale-fractional'),
                    label: Text(
                      context.tr(
                        'كسرية (0.5، 1.25)',
                        'Fractional (0.5, 1.25)',
                      ),
                    ),
                    selected: isFractional,
                    onSelected: widget.canChangeScale
                        ? (selected) {
                            if (selected) {
                              setState(() => _scale = fractionalValue);
                            }
                          }
                        : null,
                  ),
                ],
              ),
              if (!widget.canChangeScale) ...[
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: semantic.innerTile,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    context.tr(
                      'لا يمكن تغيير نوع القياس بعد استخدام الوحدة في أصناف أو فواتير',
                      'Measurement type cannot be changed after the unit is used by products or invoices',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          key: const Key('unit-save-button'),
          onPressed: _submit,
          child: Text(context.l10n.save),
        ),
      ],
    );
  }
}
