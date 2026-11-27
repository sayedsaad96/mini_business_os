import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('يرجى تفعيل الفرع أولاً')));
      return;
    }
    setState(() => _isSaving = true);

    try {
      final openVal = double.tryParse(_openingBalanceController.text.trim());
      final openingBalance = openVal != null && openVal > 0
          ? Money.fromMajor(openVal)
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم حفظ بيانات المورد بنجاح'),
            backgroundColor: AppTheme.emeraldAction,
          ),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ أثناء الحفظ: $e'), backgroundColor: AppTheme.roseDanger),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _partiesCubit,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.supplierToEdit == null ? 'إضافة مورد جديد' : 'تعديل بيانات المورد'),
        ),
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 750),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildSectionTitle('1. البيانات الأساسية للمورد والشركة'),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'اسم الشركة / المصنع / المورد (مطلوب) *',
                          hintText: 'مثال: شركة النصر للخيوط أو مؤسسة الهدى للأزرار',
                          prefixIcon: Icon(Icons.business_outlined),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'يرجى إدخال اسم المورد' : null,
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _contactPersonController,
                              decoration: const InputDecoration(
                                labelText: 'اسم مسؤول المبيعات / الموزع (اختياري)',
                                hintText: 'أ / إبراهيم كمال',
                                prefixIcon: Icon(Icons.badge_outlined),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'رقم الهاتف / واتساب',
                                hintText: '01XXXXXXXXX',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      TextFormField(
                        controller: _addressController,
                        decoration: const InputDecoration(
                          labelText: 'العنوان أو مقر المصنع / المخزن',
                          hintText: 'مثال: العاشر من رمضان - المنطقة الصناعية',
                          prefixIcon: Icon(Icons.location_on_outlined),
                        ),
                      ),
                      const SizedBox(height: 14),

                      TextFormField(
                        controller: _notesController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'ملاحظات تجارية (شروط الدفع، فترات السماح)',
                          prefixIcon: Icon(Icons.note_alt_outlined),
                        ),
                      ),
                      const SizedBox(height: 24),

                      if (widget.supplierToEdit == null) ...[
                        _buildSectionTitle('2. الرصيد الافتتاحي السابق (إن وجد)'),
                        const SizedBox(height: 8),
                        Text(
                          'إذا كانت هناك مديونيات أو دفعات مقدمة مسجلة قبل استخدام النظام، أدخلها هنا لتوثيقها تلقائياً.',
                          style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _openingBalanceController,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(
                                  labelText: 'مبلغ الرصيد الافتتاحي (ج.م)',
                                  hintText: '0.00',
                                  prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                                  suffixText: 'ج.م',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<TransactionDirection>(
                                initialValue: _openingDirection,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'طبيعة الرصيد',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: TransactionDirection.credit,
                                    child: Text('مستحق للمورد (مديونية علينا له)'),
                                  ),
                                  DropdownMenuItem(
                                    value: TransactionDirection.debit,
                                    child: Text('رصيد مقدم (لنا فلوس عنده)'),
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

                      ElevatedButton(
                        onPressed: _isSaving ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _isSaving
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Text('حفظ بيانات المورد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
    );
  }
}
