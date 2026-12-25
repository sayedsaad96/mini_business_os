import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/merchant_settings.dart';
import '../../domain/repositories/settings_repository.dart';

class MerchantSettingsScreen extends StatefulWidget {
  const MerchantSettingsScreen({super.key});

  @override
  State<MerchantSettingsScreen> createState() => _MerchantSettingsScreenState();
}

class _MerchantSettingsScreenState extends State<MerchantSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _businessNameController = TextEditingController();
  final _branchNameController = TextEditingController();
  final _ownerNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _currencyController = TextEditingController();
  final _taxNumberController = TextEditingController();
  final _taxRateController = TextEditingController();
  final _defaultCreditController = TextEditingController();
  final _logoPathController = TextEditingController();

  MerchantSettingsModel? _loaded;
  bool _loading = true;
  bool _saving = false;
  bool _taxesEnabled = false;
  bool _pricesIncludeTax = false;
  bool _defaultProductTaxable = true;
  bool _allowNegativeStock = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _businessNameController.dispose();
    _branchNameController.dispose();
    _ownerNameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _currencyController.dispose();
    _taxNumberController.dispose();
    _taxRateController.dispose();
    _defaultCreditController.dispose();
    _logoPathController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final activation = getIt<ActivationRepository>();
      final merchant = await activation.getActiveMerchant();
      final branch = await activation.getActiveBranch();
      if (merchant == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final settings = await getIt<SettingsRepository>().getSettings(
        merchant.id,
        branchId: branch?.id,
      );
      if (!mounted) return;
      _loaded = settings;
      _businessNameController.text = settings.businessName;
      _branchNameController.text = settings.branchName ?? '';
      _ownerNameController.text = settings.ownerName ?? '';
      _phoneController.text = settings.phone ?? '';
      _addressController.text = settings.address ?? '';
      _currencyController.text = settings.currency;
      _taxNumberController.text = settings.taxNumber ?? '';
      _taxRateController.text =
          (settings.defaultTaxRateBasisPoints / 100).toStringAsFixed(2);
      _defaultCreditController.text = settings.defaultCreditLimit == null
          ? ''
          : (settings.defaultCreditLimit! / 100).toStringAsFixed(2);
      _logoPathController.text = settings.logoPath ?? '';
      setState(() {
        _taxesEnabled = settings.taxesEnabled;
        _pricesIncludeTax = settings.pricesIncludeTax;
        _defaultProductTaxable = settings.defaultProductTaxable;
        _allowNegativeStock = settings.allowNegativeStock;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnackBar(
          context,
          'تعذر تحميل الإعدادات: $e',
          type: AppSnackBarType.error,
        );
      }
    }
  }

  Future<void> _save() async {
    final current = _loaded;
    if (current == null || _saving || !_formKey.currentState!.validate()) return;
    final parsedRate = double.tryParse(_taxRateController.text.trim()) ?? 0;
    final rateBasisPoints = (parsedRate * 100).round();
    final creditText = _defaultCreditController.text.trim();
    final creditLimit = creditText.isEmpty
        ? null
        : ((double.tryParse(creditText) ?? 0) * 100).round();

    setState(() => _saving = true);
    try {
      final updated = await getIt<SettingsRepository>().saveSettings(
        current.copyWith(
          businessName: _businessNameController.text.trim(),
          branchName: _branchNameController.text.trim(),
          ownerName: _ownerNameController.text.trim(),
          phone: _phoneController.text.trim(),
          address: _addressController.text.trim(),
          currency: _currencyController.text.trim().toUpperCase(),
          taxNumber: _taxNumberController.text.trim(),
          logoPath: _logoPathController.text.trim(),
          taxesEnabled: _taxesEnabled,
          defaultTaxRateBasisPoints: rateBasisPoints,
          pricesIncludeTax: _pricesIncludeTax,
          defaultProductTaxable: _defaultProductTaxable,
          allowNegativeStock: _allowNegativeStock,
          defaultCreditLimit: creditLimit,
        ),
        branchId: current.branchId,
      );
      if (!mounted) return;
      _loaded = updated;
      showAppSnackBar(
        context,
        'تم حفظ إعدادات النشاط والضرائب بنجاح',
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (mounted) {
        showAppSnackBar(context, '$e', type: AppSnackBarType.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات النشاط والضرائب')),
      body: _loading
          ? const LoadingView(items: 5)
          : _loaded == null
          ? const Center(child: Text('لا يوجد نشاط مفعّل لعرض إعداداته'))
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'بيانات النشاط والفرع',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('settings-business-name'),
                          controller: _businessNameController,
                          decoration: const InputDecoration(
                            labelText: 'اسم النشاط التجاري *',
                            prefixIcon: Icon(AppIcons.store),
                          ),
                          validator: (v) =>
                              v == null || v.trim().isEmpty ? 'مطلوب' : null,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _branchNameController,
                          decoration: const InputDecoration(
                            labelText: 'اسم الفرع الحالي',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _ownerNameController,
                          decoration: const InputDecoration(
                            labelText: 'اسم المالك',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _phoneController,
                          decoration: const InputDecoration(
                            labelText: 'هاتف النشاط',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _addressController,
                          decoration: const InputDecoration(
                            labelText: 'العنوان',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          key: const Key('settings-currency'),
                          controller: _currencyController,
                          decoration: const InputDecoration(
                            labelText: 'العملة (مثل EGP أو SAR)',
                            helperText:
                                'يُمنع تغيير العملة بعد تسجيل أي معاملات مرحّلة',
                          ),
                          validator: (v) =>
                              v == null || v.trim().isEmpty ? 'مطلوب' : null,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _logoPathController,
                          decoration: const InputDecoration(
                            labelText: 'مسار الشعار (اختياري)',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'إعدادات الضرائب',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        SwitchListTile(
                          key: const Key('settings-taxes-enabled'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('تفعيل الضريبة على المسودات الجديدة'),
                          subtitle: const Text(
                            'لا تتأثر الفواتير المرحلة أو المرتجعات السابقة',
                          ),
                          value: _taxesEnabled,
                          onChanged: (v) => setState(() => _taxesEnabled = v),
                        ),
                        TextFormField(
                          key: const Key('settings-tax-rate'),
                          controller: _taxRateController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'نسبة الضريبة الافتراضية (%)',
                          ),
                          validator: (v) {
                            final rate = double.tryParse(v?.trim() ?? '');
                            if (rate == null || rate < 0 || rate > 100) {
                              return 'أدخل نسبة بين 0 و 100';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _taxNumberController,
                          decoration: const InputDecoration(
                            labelText: 'الرقم الضريبي (اختياري)',
                          ),
                        ),
                        SwitchListTile(
                          key: const Key('settings-prices-include-tax'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('الأسعار شاملة الضريبة'),
                          value: _pricesIncludeTax,
                          onChanged: (v) =>
                              setState(() => _pricesIncludeTax = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('الأصناف الجديدة خاضعة للضريبة افتراضياً'),
                          value: _defaultProductTaxable,
                          onChanged: (v) =>
                              setState(() => _defaultProductTaxable = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'سياسات المخزون والائتمان',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('السماح بالبيع بالسالب للمخزون'),
                          value: _allowNegativeStock,
                          onChanged: (v) =>
                              setState(() => _allowNegativeStock = v),
                        ),
                        TextFormField(
                          controller: _defaultCreditController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'حد الائتمان الافتراضي للعملاء (اختياري)',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton.icon(
                    key: const Key('settings-save-button'),
                    onPressed: _saving ? null : _save,
                    icon: const Icon(AppIcons.save),
                    label: Text(_saving ? 'جاري الحفظ...' : 'حفظ الإعدادات'),
                  ),
                ],
              ),
            ),
    );
  }
}
