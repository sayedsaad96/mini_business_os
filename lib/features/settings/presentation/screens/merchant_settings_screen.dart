import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../app/locale_cubit.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/section_header.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../activation/data/services/commercial_client.dart';
import '../../data/services/profile_sync.dart';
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
  Stream<String?>? _review;
  bool _loading = true;
  bool _saving = false;
  bool _taxesEnabled = false;
  bool _pricesIncludeTax = false;
  bool _defaultProductTaxable = true;
  bool _allowNegativeStock = false;
  bool _manufacturingEnabled = false;
  bool _multiWarehouseEnabled = false;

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
      if (getIt.isRegistered<CommercialClient>()) {
        _review = ProfileSync(getIt<AppDatabase>()).watchState(merchant.id);
      }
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
        _manufacturingEnabled = settings.manufacturingEnabled;
        _multiWarehouseEnabled = settings.multiWarehouseEnabled;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnackBar(
          context,
          context.tr(
            'تعذر تحميل الإعدادات: $e',
            'Unable to load settings: $e',
          ),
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
          manufacturingEnabled: _manufacturingEnabled,
          multiWarehouseEnabled: _multiWarehouseEnabled,
          defaultCreditLimit: creditLimit,
        ),
        branchId: current.branchId,
      );
      if (!mounted) return;
      _loaded = updated;
      showAppSnackBar(
        context,
        context.tr(
          'تم حفظ إعدادات النشاط والضرائب بنجاح',
          'Business and tax settings saved successfully',
        ),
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

  Widget _buildLanguageCard(BuildContext context) {
    if (!getIt.isRegistered<LocaleCubit>()) return const SizedBox.shrink();
    final localeCubit = getIt<LocaleCubit>();
    final strings = context.l10n;
    return BlocBuilder<LocaleCubit, Locale>(
      bloc: localeCubit,
      builder: (context, locale) {
        final currentCode = locale.languageCode == 'en' ? 'en' : 'ar';
        return AppCard(
          key: const Key('settings-language-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: strings.tr('لغة التطبيق', 'App Language'),
              ),
              Text(
                strings.tr(
                  'اختر لغة العرض واتجاه الواجهة',
                  'Choose display language and layout direction',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              SegmentedButton<String>(
                key: const Key('settings-language-selector'),
                segments: const [
                  ButtonSegment<String>(
                    value: 'ar',
                    label: Text('العربية'),
                    icon: Icon(Icons.language),
                  ),
                  ButtonSegment<String>(
                    value: 'en',
                    label: Text('English'),
                    icon: Icon(Icons.translate),
                  ),
                ],
                selected: {currentCode},
                onSelectionChanged: (selection) {
                  if (selection.isEmpty) return;
                  localeCubit.setLocale(Locale(selection.first));
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.settings,
          title: strings.catSettings,
          tone: AppTone.neutral,
        ),
      ),
      body: _loading
          ? const LoadingView(items: 5)
          : _loaded == null
          ? PageContainer(
              maxWidth: 820,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  if (getIt.isRegistered<LocaleCubit>()) ...[
                    _buildLanguageCard(context),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  Center(
                    child: Text(
                      strings.tr(
                        'لا يوجد نشاط مفعّل لعرض إعداداته',
                        'No activated business to show settings for',
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Form(
              key: _formKey,
              child: PageContainer(
                maxWidth: 820,
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    if (getIt.isRegistered<LocaleCubit>()) ...[
                      _buildLanguageCard(context),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionHeader(
                            title: strings.tr(
                              'بيانات النشاط والفرع',
                              'Business & Branch Details',
                            ),
                          ),
                          if (_review != null)
                            StreamBuilder<String?>(
                              stream: _review,
                              builder: (context, snapshot) {
                                final text = switch (snapshot.data) {
                                  'queued' => strings.tr('تم حفظ بيانات النشاط محليًا، في انتظار المزامنة.', 'Business details saved locally. Waiting for sync.'),
                                  'pending' => strings.tr('تعديل بيانات النشاط بانتظار مراجعة الإدارة.', 'Business changes are pending review.'),
                                  'conflict' => strings.tr('يوجد تعديل آخر على الخادم. تواصل مع الإدارة لمراجعته.', 'Conflicting business changes. Contact support for review.'),
                                  'rejected' => strings.tr('رُفض التعديل. أعد فتح الصفحة لعرض البيانات المعتمدة.', 'Changes declined. Reopen this page to see the approved details.'),
                                  'approved' => strings.tr('اعتمدت الإدارة التعديل.', 'Business changes approved.'),
                                  _ => null,
                                };
                                return text == null ? const SizedBox.shrink() : Padding(
                                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                                  child: Text(text),
                                );
                              },
                            ),
                        TextFormField(
                          key: const Key('settings-business-name'),
                          controller: _businessNameController,
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'اسم النشاط التجاري *',
                              'Business name *',
                            ),
                            prefixIcon: const Icon(AppIcons.store),
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? strings.tr('مطلوب', 'Required')
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _branchNameController,
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'اسم الفرع الحالي',
                              'Current branch name',
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _ownerNameController,
                          decoration: InputDecoration(
                            labelText: strings.tr('اسم المالك', 'Owner name'),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _phoneController,
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'هاتف النشاط',
                              'Business phone',
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _addressController,
                          decoration: InputDecoration(
                            labelText: strings.tr('العنوان', 'Address'),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          key: const Key('settings-currency'),
                          controller: _currencyController,
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'العملة (مثل EGP أو SAR)',
                              'Currency (e.g. EGP or SAR)',
                            ),
                            helperText: strings.tr(
                              'يُمنع تغيير العملة بعد تسجيل أي معاملات مرحّلة',
                              'Currency cannot be changed after posted transactions exist',
                            ),
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? strings.tr('مطلوب', 'Required')
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _logoPathController,
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'مسار الشعار (اختياري)',
                              'Logo path (optional)',
                            ),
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
                        SectionHeader(
                          title: strings.tr('إعدادات الضرائب', 'Tax Settings'),
                        ),
                        SwitchListTile(
                          key: const Key('settings-taxes-enabled'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            strings.tr(
                              'تفعيل الضريبة على المسودات الجديدة',
                              'Enable tax on new drafts',
                            ),
                          ),
                          subtitle: Text(
                            strings.tr(
                              'لا تتأثر الفواتير المرحلة أو المرتجعات السابقة',
                              'Posted invoices and previous returns are unaffected',
                            ),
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
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'نسبة الضريبة الافتراضية (%)',
                              'Default tax rate (%)',
                            ),
                          ),
                          validator: (v) {
                            final rate = double.tryParse(v?.trim() ?? '');
                            if (rate == null || rate < 0 || rate > 100) {
                              return strings.tr(
                                'أدخل نسبة بين 0 و 100',
                                'Enter a rate between 0 and 100',
                              );
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _taxNumberController,
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'الرقم الضريبي (اختياري)',
                              'Tax number (optional)',
                            ),
                          ),
                        ),
                        SwitchListTile(
                          key: const Key('settings-prices-include-tax'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            strings.tr(
                              'الأسعار شاملة الضريبة',
                              'Prices include tax',
                            ),
                          ),
                          value: _pricesIncludeTax,
                          onChanged: (v) =>
                              setState(() => _pricesIncludeTax = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            strings.tr(
                              'الأصناف الجديدة خاضعة للضريبة افتراضياً',
                              'New items are taxable by default',
                            ),
                          ),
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
                        SectionHeader(
                          title: strings.tr(
                            'سياسات المخزون والائتمان',
                            'Inventory & Credit Policies',
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            strings.tr(
                              'السماح بالبيع بالسالب للمخزون',
                              'Allow negative stock sales',
                            ),
                          ),
                          value: _allowNegativeStock,
                          onChanged: (v) =>
                              setState(() => _allowNegativeStock = v),
                        ),
                        TextFormField(
                          controller: _defaultCreditController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'حد الائتمان الافتراضي للعملاء (اختياري)',
                              'Default customer credit limit (optional)',
                            ),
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
                        SectionHeader(
                          title: strings.tr(
                            'التصنيع والمخازن المتعددة',
                            'Manufacturing & Multi-Warehouse',
                          ),
                        ),
                        if (_loaded?.businessPreset == BusinessPreset.factoryOperations.code)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(strings.tr(
                              'التصنيع وأوامر الإنتاج مفعّلة لنشاط المصنع',
                              'Manufacturing and production orders are included in the factory profile',
                            )),
                          )
                        else
                          SwitchListTile(
                            key: const Key('settings-manufacturing-enabled'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              strings.tr(
                                'تفعيل وحدة التصنيع وأوامر الإنتاج',
                                'Enable manufacturing & production orders',
                              ),
                            ),
                            subtitle: Text(
                              strings.tr(
                                'تتيح تصنيع المنتجات التامة من الخامات وحساب التكلفة الفعلية',
                                'Convert raw materials into finished goods with real costing',
                              ),
                            ),
                            value: _manufacturingEnabled,
                            onChanged: (v) =>
                                setState(() => _manufacturingEnabled = v),
                          ),
                        SwitchListTile(
                          key: const Key('settings-multi-warehouse-enabled'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            strings.tr(
                              'تفعيل تعدد المخازن داخل الفرع',
                              'Enable multiple warehouses per branch',
                            ),
                          ),
                          subtitle: Text(
                            strings.tr(
                              'فصل مخزن الخامات والمنتج التام والهالك مع التحويلات الداخلية',
                              'Separate raw material, finished goods, and scrap warehouses',
                            ),
                          ),
                          value: _multiWarehouseEnabled,
                          onChanged: (v) =>
                              setState(() => _multiWarehouseEnabled = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton.icon(
                    key: const Key('settings-save-button'),
                    onPressed: _saving ? null : _save,
                    icon: const Icon(AppIcons.save),
                    label: Text(
                      _saving
                          ? strings.tr('جاري الحفظ...', 'Saving...')
                          : strings.tr('حفظ الإعدادات', 'Save Settings'),
                    ),
                  ),
                ],
                ),
              ),
            ),
    );
  }
}
