import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/policy_input_validator.dart';
import '../../domain/models/policy_limit.dart';
import '../../domain/models/user_role.dart';
import '../cubit/policy_settings_cubit.dart';
import '../cubit/policy_settings_state.dart';

class PolicySettingsScreen extends StatelessWidget {
  final String merchantId;

  const PolicySettingsScreen({super.key, required this.merchantId});

  @override
  Widget build(BuildContext context) {
    PolicySettingsCubit? existing;
    try {
      existing = context.read<PolicySettingsCubit>();
    } catch (_) {}

    final view = _PolicySettingsView(merchantId: merchantId);
    if (existing != null) return view;

    return BlocProvider<PolicySettingsCubit>(
      create: (_) => getIt<PolicySettingsCubit>(),
      child: view,
    );
  }
}

class _PolicySettingsView extends StatefulWidget {
  final String merchantId;

  const _PolicySettingsView({required this.merchantId});

  @override
  State<_PolicySettingsView> createState() => _PolicySettingsViewState();
}

class _PolicySettingsViewState extends State<_PolicySettingsView> {
  final _formKey = GlobalKey<FormState>();
  // Cashier controllers
  final _cashierDiscountCtrl = TextEditingController();
  final _cashierRefundCtrl = TextEditingController();
  final _cashierExpenseCtrl = TextEditingController();
  final _cashierVarianceCtrl = TextEditingController();
  bool _cashierCanEditPrice = false;
  bool _cashierCanCancel = false;

  // Manager controllers
  final _managerDiscountCtrl = TextEditingController();
  final _managerRefundCtrl = TextEditingController();
  final _managerExpenseCtrl = TextEditingController();
  final _managerEmergencyCapCtrl = TextEditingController();
  bool _managerCanEditPrice = true;
  bool _managerCanCancel = true;

  Currency _currency = Currency.egp;
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _loadCurrency();
    context.read<PolicySettingsCubit>().loadPolicies(widget.merchantId);
  }

  Future<void> _loadCurrency() async {
    if (!getIt.isRegistered<ActivationRepository>()) return;
    try {
      final merchant = await getIt<ActivationRepository>().getActiveMerchant();
      if (!mounted || merchant == null) return;
      setState(() => _currency = Currency.fromCode(merchant.currency));
    } catch (_) {
      // Keep default currency when merchant metadata is unavailable.
    }
  }

  void _initFields(Map<UserRole, PolicyLimit> policies) {
    if (_isInitialized) return;
    _isInitialized = true;

    final cashier =
        policies[UserRole.cashier] ??
        PolicyLimit.defaultsFor(
          merchantId: widget.merchantId,
          role: UserRole.cashier,
        );
    String formatAmount(Money money) => money.minorUnits % 100 == 0
        ? (money.minorUnits ~/ 100).toString()
        : (money.minorUnits / 100).toStringAsFixed(2);

    _cashierDiscountCtrl.text = cashier.maxDiscountPercent.toString();
    _cashierRefundCtrl.text = formatAmount(cashier.maxRefundAmount);
    _cashierExpenseCtrl.text = formatAmount(cashier.maxExpenseAmount);
    _cashierVarianceCtrl.text = formatAmount(cashier.maxShiftVariance);
    _cashierCanEditPrice = cashier.canEditPrice;
    _cashierCanCancel = cashier.canCancelInvoice;

    final manager =
        policies[UserRole.manager] ??
        PolicyLimit.defaultsFor(
          merchantId: widget.merchantId,
          role: UserRole.manager,
        );
    _managerDiscountCtrl.text = manager.maxDiscountPercent.toString();
    _managerRefundCtrl.text = formatAmount(manager.maxRefundAmount);
    _managerExpenseCtrl.text = formatAmount(manager.maxExpenseAmount);
    _managerEmergencyCapCtrl.text = manager.emergencyManagerCapPercent
        .toString();
    _managerCanEditPrice = manager.canEditPrice;
    _managerCanCancel = manager.canCancelInvoice;
  }

  @override
  void dispose() {
    _cashierDiscountCtrl.dispose();
    _cashierRefundCtrl.dispose();
    _cashierExpenseCtrl.dispose();
    _cashierVarianceCtrl.dispose();
    _managerDiscountCtrl.dispose();
    _managerRefundCtrl.dispose();
    _managerExpenseCtrl.dispose();
    _managerEmergencyCapCtrl.dispose();
    super.dispose();
  }

  Future<void> _savePolicies() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final cubit = context.read<PolicySettingsCubit>();
    final strings = context.l10n;
    // Retain the IDs issued by sync and limits that this form doesn't edit.
    PolicyLimit current(UserRole role) =>
        cubit.state.policies[role] ??
        PolicyLimit.defaultsFor(merchantId: widget.merchantId, role: role);

    final cashierPolicy = current(UserRole.cashier).copyWith(
      maxDiscountPercent: parsePolicyPercent(_cashierDiscountCtrl.text),
      maxRefundAmount: parsePolicyAmount(_cashierRefundCtrl.text),
      maxExpenseAmount: parsePolicyAmount(_cashierExpenseCtrl.text),
      maxShiftVariance: parsePolicyAmount(_cashierVarianceCtrl.text),
      canEditPrice: _cashierCanEditPrice,
      canCancelInvoice: _cashierCanCancel,
    );

    final managerPolicy = current(UserRole.manager).copyWith(
      maxDiscountPercent: parsePolicyPercent(_managerDiscountCtrl.text),
      maxRefundAmount: parsePolicyAmount(_managerRefundCtrl.text),
      maxExpenseAmount: parsePolicyAmount(_managerExpenseCtrl.text),
      emergencyManagerCapPercent: parsePolicyPercent(
        _managerEmergencyCapCtrl.text,
      ),
      canEditPrice: _managerCanEditPrice,
      canCancelInvoice: _managerCanCancel,
    );

    final saved = await cubit.savePolicies([cashierPolicy, managerPolicy]);

    if (!mounted) return;
    if (saved) {
      showAppSnackBar(
        context,
        strings.tr(
          'تم حفظ وتطبيق سياسات الصلاحيات بنجاح',
          'Permission policies saved and applied successfully',
        ),
        type: AppSnackBarType.success,
      );
    } else {
      showAppSnackBar(
        context,
        cubit.state.errorMessage ??
            strings.tr(
              'فشل حفظ سياسات الصلاحيات. يرجى المحاولة مرة أخرى.',
              'Failed to save permission policies. Please try again.',
            ),
        type: AppSnackBarType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final currencySuffix = _currency.localizedSymbol(strings.isEnglish);
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.policy,
          title: strings.tr(
            'سياسات وحدود الصلاحيات',
            'Permission Policies & Limits',
          ),
          tone: AppTone.info,
        ),
        centerTitle: false,
      ),
      body: AppSwitcher(
        child: BlocConsumer<PolicySettingsCubit, PolicySettingsState>(
          listener: (context, state) {
            if (state.policies.isNotEmpty) {
              _initFields(state.policies);
            }
          },
          builder: (context, state) {
            if (state.isLoading && !_isInitialized) {
              return const LoadingView(
                key: ValueKey('policy-loading'),
                items: 4,
              );
            }

            return SingleChildScrollView(
              key: const ValueKey('policy-content'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: PageContainer(
                maxWidth: 820,
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildSectionHeader(
                        context,
                        strings.tr('صلاحيات الكاشير', 'Cashier Permissions'),
                        AppIcons.pointOfSale,
                        AppTone.success,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      StaggeredEntrance(
                        index: 0,
                        child: AppCard(
                          child: Column(
                            children: [
                              TextFormField(
                                controller: _cashierDiscountCtrl,
                                keyboardType: TextInputType.number,
                                validator: (v) => validatePolicyPercentField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'أقصى نسبة خصم مسموحة (%)',
                                    'Max allowed discount (%)',
                                  ),
                                  suffixText: '%',
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _cashierRefundCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                validator: (v) => validatePolicyAmountField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'أقصى رد نقدي لمرتجع دون موافقة ($currencySuffix)',
                                    'Max cash refund without approval ($currencySuffix)',
                                  ),
                                  suffixText: currencySuffix,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _cashierExpenseCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                validator: (v) => validatePolicyAmountField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'أقصى مصروف نقدي دون موافقة ($currencySuffix)',
                                    'Max cash expense without approval ($currencySuffix)',
                                  ),
                                  suffixText: currencySuffix,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _cashierVarianceCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                validator: (v) => validatePolicyAmountField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'أقصى عجز وردية مسموح به دون موافقة ($currencySuffix)',
                                    'Max shift variance without approval ($currencySuffix)',
                                  ),
                                  suffixText: currencySuffix,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),

                      _buildSectionHeader(
                        context,
                        strings.tr('صلاحيات المدير', 'Manager Permissions'),
                        AppIcons.shield,
                        AppTone.neutral,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      StaggeredEntrance(
                        index: 1,
                        child: AppCard(
                          child: Column(
                            children: [
                              TextFormField(
                                controller: _managerDiscountCtrl,
                                keyboardType: TextInputType.number,
                                validator: (v) => validatePolicyPercentField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'سقف موافقة الخصم للمدير (%)',
                                    'Manager discount approval cap (%)',
                                  ),
                                  suffixText: '%',
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _managerRefundCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                validator: (v) => validatePolicyAmountField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'سقف موافقة المرتجع للمدير ($currencySuffix)',
                                    'Manager refund approval cap ($currencySuffix)',
                                  ),
                                  suffixText: currencySuffix,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _managerExpenseCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                validator: (v) => validatePolicyAmountField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'سقف موافقة المصروف للمدير ($currencySuffix)',
                                    'Manager expense approval cap ($currencySuffix)',
                                  ),
                                  suffixText: currencySuffix,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _managerEmergencyCapCtrl,
                                keyboardType: TextInputType.number,
                                validator: (v) => validatePolicyPercentField(
                                  v,
                                  isEnglish: strings.isEnglish,
                                ),
                                decoration: InputDecoration(
                                  labelText: strings.tr(
                                    'سقف الطوارئ للمدير (%)',
                                    'Manager emergency cap (%)',
                                  ),
                                  helperText: strings.tr(
                                    'يسمح بتجاوز الخصم حتى هذه النسبة مع توثيق كطوارئ',
                                    'Allows exceeding discount up to this percentage, logged as emergency',
                                  ),
                                  suffixText: '%',
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),

                      FilledButton.icon(
                        onPressed: state.isLoading || !_isInitialized
                            ? null
                            : _savePolicies,
                        icon: const Icon(AppIcons.save, size: 18),
                        label: Text(
                          strings.tr('حفظ السياسات', 'Save Policies'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context,
    String title,
    IconData icon,
    AppTone tone,
  ) {
    final (accent, container) = tone.resolveColors(context);
    final semantic = AppSemanticColors.of(context);

    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: container,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Icon(icon, color: accent, size: 20),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: semantic.textPrimary,
          ),
        ),
      ],
    );
  }
}
