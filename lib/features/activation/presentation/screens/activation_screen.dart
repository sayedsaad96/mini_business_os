import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/config/activation_mode.dart';
import '../../../../core/config/server_config.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/camera_scanner_screen.dart';
import '../../data/services/commercial_client.dart';
import '../../domain/models/business_preset.dart';
import 'trial_signup_dialog.dart';
import '../../domain/models/device_role.dart';
import '../../domain/repositories/activation_repository.dart';
import '../cubit/activation_cubit.dart';
import '../cubit/activation_state.dart';

class ActivationScreen extends StatelessWidget {
  const ActivationScreen({super.key, this.mode = buildActivationMode});

  final ActivationMode mode;

  @override
  Widget build(BuildContext context) {
    final demoAllowed = buildActivationMode.allowsDemo && mode.allowsDemo;
    // A production build only offers redemption when it has been provisioned
    // with a server; an unprovisioned build stays read-only.
    final productionRedeemable = !demoAllowed && isServerConfigured;
    if (!demoAllowed && !productionRedeemable) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            context.tr(
              'تفعيل النشاط والجهاز التشغيلي',
              'Business & Device Activation',
            ),
          ),
          centerTitle: true,
        ),
        body: EmptyStateView(
          icon: AppIcons.blocked,
          title: productionActivationUnavailableMessage,
        ),
      );
    }
    return BlocProvider(
      create: (_) => getIt<ActivationCubit>()..checkStatus(),
      child: _ActivationView(allowDemoSelection: demoAllowed),
    );
  }
}

class _ActivationView extends StatefulWidget {
  const _ActivationView({required this.allowDemoSelection});

  final bool allowDemoSelection;

  @override
  State<_ActivationView> createState() => _ActivationViewState();
}

class _ActivationViewState extends State<_ActivationView> {
  final _codeController = TextEditingController();
  final _deviceController = TextEditingController();
  final _pinController = TextEditingController();
  BusinessPreset _selectedPreset = BusinessPreset.garmentSupplies;
  bool _deviceInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_deviceInitialized) {
      _deviceInitialized = true;
      _deviceController.text = context.tr('كاشير الفرع 1', 'Branch Cashier 1');
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    _deviceController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  void _fillDemo(String code, BusinessPreset preset) {
    setState(() {
      _codeController.text = code;
      _selectedPreset = preset;
    });
  }

  Future<void> _openTrial({required bool recovery}) async {
    final cubit = context.read<ActivationCubit>();
    final code = await showDialog<String>(
      context: context,
      builder: (_) => TrialSignupDialog(
        client: getIt<CommercialClient>(),
        recovery: recovery,
      ),
    );
    if (!mounted || code == null || code.isEmpty) return;
    final device = _deviceController.text.trim();
    await cubit.authorizeCode(
      code: code,
      deviceName: device.isNotEmpty
          ? device
          : context.tr('جهاز الكاشير 1', 'Cashier Device 1'),
    );
  }

  Future<void> _scanActivationCode() async {
    try {
      final code = await scanWithCamera(context, qrOnly: true);
      if (!mounted || code == null) return;
      final trimmed = code.trim();
      _codeController.text = trimmed;
      if (!widget.allowDemoSelection && trimmed.isNotEmpty) {
        final device = _deviceController.text.trim();
        await context.read<ActivationCubit>().authorizeCode(
          code: trimmed,
          deviceName: device.isNotEmpty
              ? device
              : context.tr('جهاز الكاشير 1', 'Cashier Device 1'),
        );
      }
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr(
          'تعذر تشغيل الكاميرا. أدخل رمز التفعيل يدوياً.',
          'Unable to launch the camera. Enter the activation code manually.',
        ),
        type: AppSnackBarType.warning,
      );
    }
  }

  void _submit() {
    final state = context.read<ActivationCubit>().state;
    final strings = context.l10n;
    if (!widget.allowDemoSelection && state is ActivationAuthorizedPendingPin) {
      final pin = _pinController.text;
      if (!RegExp(r'^\d{4}$').hasMatch(pin) || pin == '0000') {
        showAppSnackBar(
          context,
          strings.tr(
            'اختر رمز PIN من أربعة أرقام غير 0000',
            'Choose a 4-digit PIN other than 0000',
          ),
          type: AppSnackBarType.warning,
        );
        return;
      }
      context.read<ActivationCubit>().completeLocalPinEnrollment(
        registration: state.registration,
        deviceName: state.deviceName,
        ownerPin: pin,
      );
      return;
    }

    final code = _codeController.text.trim();
    final device = _deviceController.text.trim();

    if (code.isEmpty) {
      showAppSnackBar(
        context,
        strings.tr(
          'يرجى إدخال رمز التفعيل',
          'Please enter the activation code',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    if (!widget.allowDemoSelection) {
      context.read<ActivationCubit>().authorizeCode(
        code: code,
        deviceName: device.isNotEmpty
            ? device
            : strings.tr('جهاز الكاشير 1', 'Cashier Device 1'),
      );
      return;
    }

    final pin = _pinController.text;
    if (!RegExp(r'^\d{4}$').hasMatch(pin) || pin == '0000') {
      showAppSnackBar(
        context,
        strings.tr(
          'اختر رمز PIN من أربعة أرقام غير 0000',
          'Choose a 4-digit PIN other than 0000',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    context.read<ActivationCubit>().activate(
      code: code,
      deviceName: device.isNotEmpty
          ? device
          : strings.tr('جهاز الكاشير 1', 'Cashier Device 1'),
      preset: widget.allowDemoSelection ? _selectedPreset : null,
      ownerPin: pin,
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;

    return BlocConsumer<ActivationCubit, ActivationState>(
      listener: (context, state) async {
        if (state is ActivationSuccess) {
          var isOwnerOnly = false;
          if (getIt.isRegistered<ActivationRepository>()) {
            try {
              isOwnerOnly = await getIt<ActivationRepository>()
                  .isOwnerOnlyDevice();
            } catch (_) {
              isOwnerOnly = false;
            }
          }
          if (!context.mounted) return;
          showAppSnackBar(
            context,
            isOwnerOnly
                ? strings.tr(
                    'تم تفعيل جهاز المالك بنجاح!',
                    'Owner device activated successfully!',
                  )
                : strings.tr(
                    'تم تفعيل نقطة البيع لـ "${state.merchant.businessName}" (${state.branch.name}) بنجاح!',
                    'POS activated for "${state.merchant.businessName}" (${state.branch.name}) successfully!',
                  ),
            type: AppSnackBarType.success,
          );
          context.go(isOwnerOnly ? '/owner' : '/home');
        }
      },
      builder: (context, state) {
        final pendingLocalPin =
            !widget.allowDemoSelection &&
            state is ActivationAuthorizedPendingPin;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final accent = semantic.success;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              strings.tr(
                'تفعيل النشاط والجهاز التشغيلي',
                'Business & Device Activation',
              ),
            ),
            centerTitle: true,
          ),
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
                vertical: AppSpacing.xl,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: AppCard(
                  radius: AppRadius.xxl,
                  padding: const EdgeInsets.all(28),
                  shadows: AppShadows.elevated(Theme.of(context).brightness),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand squircle emblem & title
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: AlignmentDirectional.topStart,
                              end: AlignmentDirectional.bottomEnd,
                              colors: dark
                                  ? const [Color(0xFF2DD4A0), Color(0xFF0A7A5A)]
                                  : const [
                                      Color(0xFF0A7A5A),
                                      Color(0xFF065F46),
                                    ],
                            ),
                            borderRadius: BorderRadius.circular(AppRadius.xl),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(
                                  alpha: dark ? 0.24 : 0.18,
                                ),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Icon(
                            AppIcons.store,
                            size: 32,
                            color: dark
                                ? const Color(0xFF052E22)
                                : Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Center(
                        child: Text(
                          strings.tr(
                            'ربط وتفعيل نقطة البيع بالفرع',
                            'Link & Activate POS for Branch',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: semantic.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Center(
                        child: Text(
                          widget.allowDemoSelection
                              ? strings.tr(
                                  'اختر رمز عرض لتجربة تفعيل نقطة البيع',
                                  'Choose a demo code to try POS activation',
                                )
                              : strings.tr(
                                  'أدخل رمز التفعيل الصادر من إدارة النشاط',
                                  'Enter the activation code issued by business administration',
                                ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: semantic.textSecondary,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),

                      // Failure Alert Banner
                      if (state is ActivationFailure) ...[
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: semantic.dangerContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(
                              color: semantic.danger.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                AppIcons.error,
                                color: semantic.danger,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  state.message,
                                  style: TextStyle(
                                    color: semantic.dangerOnContainer,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      // Business Presets Selector (demo builds resolve the
                      // preset locally; production gets it from the server).
                      if (widget.allowDemoSelection) ...[
                        _buildStepLabel(
                          semantic,
                          step: '1',
                          label: strings.tr(
                            '1. نوع النشاط التجاري',
                            '1. Business Type',
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          strings.tr(
                            'يضبط النظام وحدات القياس الافتراضية المناسبة لنشاطك دون تعقيد محاسبي',
                            'Configures default units suited to your business with no accounting complexity',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.textSecondary,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildPresetGrid(),
                        const SizedBox(height: 20),

                        // Demo Quick Fill Chips
                        Text(
                          strings.tr(
                            'رموز تجريبية سريعة للاختبار:',
                            'Quick demo codes for testing:',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: semantic.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ActionChip(
                              avatar: Icon(
                                AppIcons.cut,
                                size: 15,
                                color: semantic.success,
                              ),
                              label: Text(
                                strings.tr(
                                  'محل أقمشة وخياطة (ACT-GARMENT-2026)',
                                  'Fabrics & Sewing (ACT-GARMENT-2026)',
                                ),
                              ),
                              onPressed: () => _fillDemo(
                                'ACT-GARMENT-2026',
                                BusinessPreset.garmentSupplies,
                              ),
                            ),
                            ActionChip(
                              avatar: Icon(
                                AppIcons.cart,
                                size: 15,
                                color: semantic.success,
                              ),
                              label: Text(
                                strings.tr(
                                  'سوبرماركت الخير (ACT-SUPERMARKET-2026)',
                                  'Al-Khair Supermarket (ACT-SUPERMARKET-2026)',
                                ),
                              ),
                              onPressed: () => _fillDemo(
                                'ACT-SUPERMARKET-2026',
                                BusinessPreset.supermarket,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],

                      if (!pendingLocalPin) ...[
                        if (!kIsWeb &&
                            (defaultTargetPlatform == TargetPlatform.android ||
                                defaultTargetPlatform ==
                                    TargetPlatform.iOS)) ...[
                          OutlinedButton.icon(
                            key: const Key('activation-qr-scan-cta'),
                            onPressed: state is ActivationLoading
                                ? null
                                : _scanActivationCode,
                            icon: const Icon(AppIcons.qrCode),
                            label: Text(
                              strings.tr(
                                'مسح رمز QR للربط السريع',
                                'Scan QR code for quick pairing',
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        // Input 1: Activation Code
                        _buildStepLabel(
                          semantic,
                          step: widget.allowDemoSelection ? '2' : '1',
                          label: widget.allowDemoSelection
                              ? strings.tr(
                                  '2. رمز التفعيل',
                                  '2. Activation Code',
                                )
                              : strings.tr(
                                  '1. رمز التفعيل أو اقتران المالك',
                                  '1. Activation or Owner Pairing Code',
                                ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _codeController,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            hintText: strings.tr(
                              'مثال: ACT-GARMENT-2026',
                              'Example: ACT-GARMENT-2026',
                            ),
                            prefixIcon: const Icon(AppIcons.activation),
                            suffixIcon: IconButton(
                              key: const Key('activation-qr-scan-button'),
                              tooltip: strings.tr('مسح رمز QR', 'Scan QR code'),
                              onPressed: state is ActivationLoading
                                  ? null
                                  : _scanActivationCode,
                              icon: const Icon(AppIcons.qrCode),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),

                        // Input 2: Device Name
                        _buildStepLabel(
                          semantic,
                          step: widget.allowDemoSelection ? '3' : '2',
                          label: widget.allowDemoSelection
                              ? strings.tr(
                                  '3. اسم هذا الجهاز التشغيلي',
                                  '3. Operational Device Name',
                                )
                              : strings.tr(
                                  '2. اسم هذا الجهاز',
                                  '2. Device Name',
                                ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _deviceController,
                          decoration: InputDecoration(
                            hintText: strings.tr(
                              'مثال: جهاز الكاشير 1، POS شباك 2',
                              'Example: Cashier Device 1, Counter 2',
                            ),
                            prefixIcon: const Icon(AppIcons.database),
                          ),
                        ),
                        const SizedBox(height: 24),
                      ] else ...[
                        Container(
                          key: const Key('server-authorized-banner'),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: semantic.successContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(
                              color: semantic.success.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: semantic.success.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.sm,
                                  ),
                                ),
                                child: Icon(
                                  AppIcons.success,
                                  size: 18,
                                  color: semantic.success,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      state.registration.role ==
                                              DeviceRole.owner
                                          ? strings.tr(
                                              'تم التحقق من جهاز المالك بنجاح',
                                              'Owner device verified successfully',
                                            )
                                          : strings.tr(
                                              'تم التحقق من الجهاز التشغيلي بنجاح',
                                              'Operational device verified successfully',
                                            ),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: semantic.successOnContainer,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${state.registration.businessName} • ${state.registration.branchName}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: semantic.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      if (widget.allowDemoSelection || pendingLocalPin) ...[
                        _buildStepLabel(
                          semantic,
                          step: widget.allowDemoSelection ? '4' : '✓',
                          label: widget.allowDemoSelection
                              ? strings.tr('4. رمز PIN للمالك', '4. Owner PIN')
                              : strings.tr(
                                  'أنشئ رمز PIN محلي للمالك',
                                  'Create a local owner PIN',
                                ),
                        ),
                        if (pendingLocalPin) ...[
                          const SizedBox(height: 4),
                          Text(
                            strings.tr(
                              'يُحفظ رمز PIN محلياً على هذا الجهاز فقط ولا يُرسل إلى الخادم.',
                              'The PIN is stored locally on this device only and is never sent to the server.',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        TextField(
                          controller: _pinController,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(4),
                          ],
                          decoration: InputDecoration(
                            labelText: strings.tr(
                              'رمز PIN للمالك',
                              'Owner PIN',
                            ),
                            hintText: strings.tr('أربعة أرقام', 'Four digits'),
                            prefixIcon: const Icon(AppIcons.lock),
                          ),
                        ),
                        const SizedBox(height: 28),
                      ],

                      if (!widget.allowDemoSelection &&
                          !pendingLocalPin &&
                          const bool.fromEnvironment(
                            'MBOS_ENABLE_TRIAL',
                            defaultValue: false,
                          ) &&
                          getIt.isRegistered<CommercialClient>()) ...[
                        OutlinedButton(
                          key: const Key('start-trial-button'),
                          onPressed: state is ActivationLoading
                              ? null
                              : () => _openTrial(recovery: false),
                          child: Text(
                            strings.tr(
                              'ابدأ تجربة مجانية',
                              'Start a free trial',
                            ),
                          ),
                        ),
                        TextButton(
                          key: const Key('recover-trial-button'),
                          onPressed: state is ActivationLoading
                              ? null
                              : () => _openTrial(recovery: true),
                          child: Text(
                            strings.tr('استرجع حسابي', 'Recover my account'),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      // Submit Activation Button
                      FilledButton(
                        onPressed: state is ActivationLoading ? null : _submit,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: state is ActivationLoading
                            ? SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimary,
                                ),
                              )
                            : Text(
                                pendingLocalPin
                                    ? strings.tr(
                                        'حفظ رمز PIN وإتمام التفعيل',
                                        'Save PIN & Complete Activation',
                                      )
                                    : widget.allowDemoSelection
                                    ? strings.tr(
                                        'تفعيل الجهاز والبدء في التشغيل',
                                        'Activate Device & Start',
                                      )
                                    : strings.tr(
                                        'التحقق من رمز التفعيل',
                                        'Verify Activation Code',
                                      ),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStepLabel(
    AppSemanticColors semantic, {
    required String step,
    required String label,
  }) {
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: semantic.successContainer,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Text(
            step,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: semantic.successOnContainer,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: semantic.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  IconData _presetIcon(BusinessPreset preset) => switch (preset) {
    BusinessPreset.garmentSupplies => AppIcons.cut,
    BusinessPreset.supermarket => AppIcons.cart,
    BusinessPreset.clothing => AppIcons.price,
    BusinessPreset.generalTrade => AppIcons.store,
  };

  Widget _buildPresetGrid() {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final accent = semantic.success;

    return RadioGroup<BusinessPreset>(
      groupValue: _selectedPreset,
      onChanged: (val) {
        if (val != null) setState(() => _selectedPreset = val);
      },
      child: Column(
        children: BusinessPreset.values.map((preset) {
          final isSelected = _selectedPreset == preset;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () {
                  setState(() {
                    _selectedPreset = preset;
                  });
                },
                child: AnimatedContainer(
                  duration: AppDurations.fast,
                  curve: AppCurves.enter,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? semantic.successContainer
                        : semantic.cardBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      color: isSelected ? accent : semantic.cardBorder,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Semantics(
                        label: preset.localizedName(strings.isEnglish),
                        child: Radio<BusinessPreset>(value: preset),
                      ),
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? accent.withValues(alpha: 0.14)
                              : semantic.innerTile,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Icon(
                          _presetIcon(preset),
                          size: 18,
                          color: isSelected ? accent : semantic.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              preset.localizedName(strings.isEnglish),
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: isSelected
                                    ? semantic.successOnContainer
                                    : semantic.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              preset.localizedDescription(strings.isEnglish),
                              style: TextStyle(
                                fontSize: 12,
                                color: semantic.textSecondary,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
