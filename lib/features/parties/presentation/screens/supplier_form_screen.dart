import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/money/money_input.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/party_transaction.dart';
import '../cubit/parties_cubit.dart';

class SupplierFormScreen extends StatefulWidget {
  final Supplier? supplierToEdit;

  const SupplierFormScreen({super.key, this.supplierToEdit});

  @override
  State<SupplierFormScreen> createState() => _SupplierFormScreenState();
}

class _SupplierFormScreenState extends State<SupplierFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _contactPersonController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  final _openingBalanceController = TextEditingController();

  TransactionDirection _openingDirection = TransactionDirection
      .credit; // Default for supplier: payable (علينا فلوس له)
  bool _isSaving = false;
  late final PartiesCubit _partiesCubit;
  String? _merchantId;
  String? _branchId;

  @override
  void initState() {
    super.initState();
    _partiesCubit = getIt<PartiesCubit>();
    _loadMetadata();
  }

  Future<void> _loadMetadata() async {
    final activationRepo = getIt<ActivationRepository>();
    final device = await activationRepo.getActiveDevice();
    _merchantId = device?.merchantId;
    _branchId = device?.branchId;

    if (widget.supplierToEdit != null) {
      final s = widget.supplierToEdit!;
      _nameController.text = s.name;
      _contactPersonController.text = s.contactPerson ?? '';
      _phoneController.text = s.phone ?? '';
      _addressController.text = s.address ?? '';
      _notesController.text = s.notes ?? '';
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameController.dispose();
    _contactPersonController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _notesController.dispose();
    _openingBalanceController.dispose();
    _partiesCubit.close();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_merchantId == null || _branchId == null) {
      showAppSnackBar(
        context,
        context.tr('يرجى تفعيل الفرع أولاً', 'Please activate the branch first'),
        type: AppSnackBarType.warning,
      );
      return;
    }
    setState(() => _isSaving = true);

    try {
      final parsedOpening = parseOptionalNonNegativeMoney(
        _openingBalanceController.text,
      );
      final openingBalance = parsedOpening != null && parsedOpening.isPositive
          ? parsedOpening
          : null;

      final suppId = widget.supplierToEdit?.id ?? const Uuid().v4();

      final supplier = Supplier(
        id: suppId,
        merchantId: _merchantId!,
        branchId: _branchId,
        name: _nameController.text.trim(),
        contactPerson: _contactPersonController.text.trim().isEmpty
            ? null
            : _contactPersonController.text.trim(),
        phone: _phoneController.text.trim().isEmpty
            ? null
            : _phoneController.text.trim(),
        address: _addressController.text.trim().isEmpty
            ? null
            : _addressController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
        isActive: true,
      );

      await _partiesCubit.saveSupplier(
        supplier,
        initialBalance: openingBalance,
        initialDirection: _openingDirection,
        branchId: _branchId,
      );

      if (mounted) {
        showAppSnackBar(
          context,
          context.tr('تم حفظ بيانات المورد بنجاح', 'Supplier saved successfully'),
          type: AppSnackBarType.success,
        );
        context.pop(suppId);
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          context.tr('حدث خطأ أثناء الحفظ: $e', 'An error occurred while saving: $e'),
          type: AppSnackBarType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final currencySymbol = Money.zero().currency.localizedSymbol(strings.isEnglish);
    return BlocProvider.value(
      value: _partiesCubit,
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(
            icon: AppIcons.suppliers,
            title: widget.supplierToEdit == null
                ? strings.tr('إضافة مورد جديد', 'Add New Supplier')
                : strings.tr('تعديل بيانات المورد', 'Edit Supplier'),
            tone: AppTone.warning,
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: PageContainer(
            maxWidth: 800,
            child: Form(
              key: _formKey,
              child: AppCard(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      _buildSectionTitle(strings.tr('1. البيانات الأساسية للمورد والشركة', '1. Basic Supplier & Company Details')),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _nameController,
                        decoration: InputDecoration(
                          labelText: strings.tr(
                            'اسم الشركة / المصنع / المورد (مطلوب) *',
                            'Company / Factory / Supplier Name (Required) *',
                          ),
                          hintText: strings.tr(
                            'مثال: شركة النصر للخيوط أو مؤسسة الهدى للأزرار',
                            'e.g. Al-Nasr Yarns Co. or Al-Huda Buttons',
                          ),
                          prefixIcon: const Icon(AppIcons.store),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? strings.tr('يرجى إدخال اسم المورد', 'Please enter supplier name')
                            : null,
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _contactPersonController,
                              decoration: InputDecoration(
                                labelText: strings.tr(
                                  'اسم مسؤول المبيعات / الموزع (اختياري)',
                                  'Sales Rep / Contact Person (Optional)',
                                ),
                                hintText: strings.tr('أ / إبراهيم كمال', 'Mr. Ibrahim Kamal'),
                                prefixIcon: const Icon(AppIcons.person),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                labelText: strings.tr('رقم الهاتف / واتساب', 'Phone / WhatsApp'),
                                hintText: '01XXXXXXXXX',
                                prefixIcon: const Icon(AppIcons.phone),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      TextFormField(
                        controller: _addressController,
                        decoration: InputDecoration(
                          labelText: strings.tr(
                            'العنوان أو مقر المصنع / المخزن',
                            'Factory / Warehouse Address',
                          ),
                          hintText: strings.tr(
                            'مثال: العاشر من رمضان - المنطقة الصناعية',
                            'e.g. 10th of Ramadan - Industrial Zone',
                          ),
                          prefixIcon: const Icon(AppIcons.location),
                        ),
                      ),
                      const SizedBox(height: 14),

                      TextFormField(
                        controller: _notesController,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: strings.tr(
                            'ملاحظات تجارية (شروط الدفع، فترات السماح)',
                            'Business Notes (payment terms, grace periods)',
                          ),
                          prefixIcon: const Icon(AppIcons.note),
                        ),
                      ),
                      const SizedBox(height: 24),

                      if (widget.supplierToEdit == null) ...[
                        _buildSectionTitle(strings.tr('2. الرصيد الافتتاحي السابق (إن وجد)', '2. Previous Opening Balance (if any)')),
                        const SizedBox(height: 8),
                        Text(
                          strings.tr(
                            'إذا كانت هناك مديونيات أو دفعات مقدمة مسجلة قبل استخدام النظام، أدخلها هنا لتوثيقها تلقائياً.',
                            'If there are prior payables or advance payments before using the system, enter them here to record them automatically.',
                          ),
                          style: TextStyle(fontSize: 13, color: semantic.textSecondary),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _openingBalanceController,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                validator: (v) => validateOptionalNonNegativeMoney(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'مبلغ الرصيد الافتتاحي ($currencySymbol)',
                                    'Opening Balance ($currencySymbol)',
                                  ),
                                  hintText: '0.00',
                                  prefixIcon: const Icon(AppIcons.wallet),
                                  suffixText: currencySymbol,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<TransactionDirection>(
                                initialValue: _openingDirection,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: strings.tr('طبيعة الرصيد', 'Balance Type'),
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: TransactionDirection.credit,
                                    child: Text(strings.tr('مستحق للمورد (مديونية علينا له)', 'Payable to Supplier (we owe)')),
                                  ),
                                  DropdownMenuItem(
                                    value: TransactionDirection.debit,
                                    child: Text(strings.tr('رصيد مقدم (لنا فلوس عنده)', 'Advance Balance (owed to us)')),
                                  ),
                                ],
                                onChanged: (val) {
                                  if (val != null) setState(() => _openingDirection = val);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 28),
                      ],

                      FilledButton.icon(
                        onPressed: _isSaving ? null : _submit,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        icon: _isSaving
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(AppIcons.save),
                        label: Text(
                          strings.tr('حفظ بيانات المورد', 'Save Supplier'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    final semantic = AppSemanticColors.of(context);
    return Text(
      title,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: semantic.textPrimary),
    );
  }
}
