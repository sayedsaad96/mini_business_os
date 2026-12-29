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
      showAppSnackBar(
        context,
        context.tr('يرجى تفعيل الفرع أولاً', 'Please activate the branch first'),
        type: AppSnackBarType.warning,
      );
      return;
    }
    setState(() => _isSaving = true);

    try {
      final creditLimit = parseOptionalNonNegativeMoney(
        _creditLimitController.text,
      );

      final parsedOpening = parseOptionalNonNegativeMoney(
        _openingBalanceController.text,
      );
      final openingBalance = parsedOpening != null && parsedOpening.isPositive
          ? parsedOpening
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
        showAppSnackBar(
          context,
          context.tr('تم حفظ بيانات العميل بنجاح', 'Customer saved successfully'),
          type: AppSnackBarType.success,
        );
        context.pop();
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
            icon: AppIcons.person,
            title: widget.customerToEdit == null
                ? strings.tr('إضافة عميل جديد', 'Add New Customer')
                : strings.tr('تعديل بيانات العميل', 'Edit Customer'),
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
                      _buildSectionTitle(strings.tr('1. البيانات الأساسية للعميل', '1. Basic Customer Details')),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _nameController,
                        decoration: InputDecoration(
                          labelText: strings.tr(
                            'اسم العميل / الأتيليه / المشغل (مطلوب) *',
                            'Customer / Atelier / Workshop Name (Required) *',
                          ),
                          hintText: strings.tr(
                            'مثال: مشغل الفردوس أو أحمد عبد الله',
                            'e.g. Al-Firdaws Workshop or Ahmed Abdullah',
                          ),
                          prefixIcon: const Icon(AppIcons.person),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? strings.tr('يرجى إدخال اسم العميل', 'Please enter customer name')
                            : null,
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                labelText: strings.tr(
                                  'رقم الهاتف / واتساب (اختياري)',
                                  'Phone / WhatsApp (Optional)',
                                ),
                                hintText: '010XXXXXXXX',
                                prefixIcon: const Icon(AppIcons.phone),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _creditLimitController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              validator: (v) => validateOptionalNonNegativeMoney(
                                v,
                                isEnglish: strings.isEnglish,
                              ),
                              decoration: InputDecoration(
                                labelText: strings.tr(
                                  'سقف حد الائتمان ($currencySymbol) (اختياري)',
                                  'Credit Limit ($currencySymbol) (Optional)',
                                ),
                                hintText: '0.00 $currencySymbol',
                                prefixIcon: const Icon(AppIcons.credit),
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
                            'العنوان أو مكان العمل (اختياري)',
                            'Address or Workplace (Optional)',
                          ),
                          hintText: strings.tr(
                            'مثال: حي الأزهر - القاهرة',
                            'e.g. Al-Azhar District - Cairo',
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
                            'ملاحظات تجارية خاصة بالعميل',
                            'Customer Business Notes',
                          ),
                          prefixIcon: const Icon(AppIcons.note),
                        ),
                      ),
                      const SizedBox(height: 24),

                      if (widget.customerToEdit == null) ...[
                        _buildSectionTitle(strings.tr('2. الرصيد الافتتاحي السابق (إن وجد)', '2. Previous Opening Balance (if any)')),
                        const SizedBox(height: 8),
                        Text(
                          strings.tr(
                            'إذا كان للعميل حساب سابق قبل بدء استخدام النظام، سجله هنا ليتم إنشاء قيد افتتاحي تلقائي.',
                            'If this customer has a prior balance before using the system, enter it here to create an opening entry automatically.',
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
                                    value: TransactionDirection.debit,
                                    child: Text(strings.tr('مدين (عليه فلوس للمحل)', 'Debit (owes the store)')),
                                  ),
                                  DropdownMenuItem(
                                    value: TransactionDirection.credit,
                                    child: Text(strings.tr('دائن (له رصيد مقدم للمحل)', 'Credit (advance credit)')),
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
                          strings.tr('حفظ بيانات العميل', 'Save Customer'),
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
