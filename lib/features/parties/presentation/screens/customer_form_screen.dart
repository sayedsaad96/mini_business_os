import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/party_transaction.dart';
import '../cubit/parties_cubit.dart';

class CustomerFormScreen extends StatefulWidget {
  final Customer? customerToEdit;

  const CustomerFormScreen({super.key, this.customerToEdit});

  @override
  State<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends State<CustomerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  final _creditLimitController = TextEditingController();
  final _openingBalanceController = TextEditingController();

  TransactionDirection _openingDirection =
      TransactionDirection.debit; // Default: debtor (عليه فلوس)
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

    if (widget.customerToEdit != null) {
      final c = widget.customerToEdit!;
      _nameController.text = c.name;
      _phoneController.text = c.phone ?? '';
      _addressController.text = c.address ?? '';
      _notesController.text = c.notes ?? '';
      if (c.creditLimit != null) {
        _creditLimitController.text = (c.creditLimit!.minorUnits / 100).toStringAsFixed(2);
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _notesController.dispose();
    _creditLimitController.dispose();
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
      final creditVal = double.tryParse(_creditLimitController.text.trim());
      final creditLimit = creditVal != null && creditVal > 0
          ? Money.fromMajor(creditVal)
          : null;

      final openVal = double.tryParse(_openingBalanceController.text.trim());
      final openingBalance = openVal != null && openVal > 0
          ? Money.fromMajor(openVal)
          : null;

      final custId = widget.customerToEdit?.id ?? const Uuid().v4();

      final customer = Customer(
        id: custId,
        merchantId: _merchantId!,
        branchId: _branchId,
        name: _nameController.text.trim(),
        phone: _phoneController.text.trim().isEmpty
            ? null
            : _phoneController.text.trim(),
        address: _addressController.text.trim().isEmpty
            ? null
            : _addressController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
        creditLimit: creditLimit,
        isActive: true,
      );

      await _partiesCubit.saveCustomer(
        customer,
        initialBalance: openingBalance,
        initialDirection: _openingDirection,
        branchId: _branchId,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم حفظ بيانات العميل بنجاح'),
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
          title: Text(widget.customerToEdit == null ? 'إضافة عميل جديد' : 'تعديل بيانات العميل'),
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
                      _buildSectionTitle('1. البيانات الأساسية للعميل'),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'اسم العميل / الأتيليه / المشغل (مطلوب) *',
                          hintText: 'مثال: مشغل الفردوس أو أحمد عبد الله',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'يرجى إدخال اسم العميل' : null,
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'رقم الهاتف / واتساب (اختياري)',
                                hintText: '010XXXXXXXX',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _creditLimitController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                labelText: 'سقف حد الائتمان بالجنيه (اختياري)',
                                hintText: '0.00 ج.م',
                                prefixIcon: Icon(Icons.gavel_outlined),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      TextFormField(
                        controller: _addressController,
                        decoration: const InputDecoration(
                          labelText: 'العنوان أو مكان العمل (اختياري)',
                          hintText: 'مثال: حي الأزهر - القاهرة',
                          prefixIcon: Icon(Icons.location_on_outlined),
                        ),
                      ),
                      const SizedBox(height: 14),

                      TextFormField(
                        controller: _notesController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'ملاحظات تجارية خاصة بالعميل',
                          prefixIcon: Icon(Icons.note_alt_outlined),
                        ),
                      ),
                      const SizedBox(height: 24),

                      if (widget.customerToEdit == null) ...[
                        _buildSectionTitle('2. الرصيد الافتتاحي السابق (إن وجد)'),
                        const SizedBox(height: 8),
                        Text(
                          'إذا كان للعميل حساب سابق قبل بدء استخدام النظام، سجله هنا ليتم إنشاء قيد افتتاحي تلقائي.',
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
                                    value: TransactionDirection.debit,
                                    child: Text('مدين (عليه فلوس للمحل)'),
                                  ),
                                  DropdownMenuItem(
                                    value: TransactionDirection.credit,
                                    child: Text('دائن (له رصيد مقدم للمحل)'),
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
                            : const Text('حفظ بيانات العميل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
