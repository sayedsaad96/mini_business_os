import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/config/activation_mode.dart';
import '../../../../core/config/server_config.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/business_preset.dart';
import '../../domain/models/device_role.dart';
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
          title: const Text('تفعيل النشاط والجهاز التشغيلي'),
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
  final _deviceController = TextEditingController(text: 'كاشير الفرع 1');
  final _pinController = TextEditingController();
  BusinessPreset _selectedPreset = BusinessPreset.garmentSupplies;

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

  void _submit() {
    final state = context.read<ActivationCubit>().state;
    if (!widget.allowDemoSelection && state is ActivationAuthorizedPendingPin) {
      final pin = _pinController.text;
      if (!RegExp(r'^\d{4}$').hasMatch(pin) || pin == '0000') {
        showAppSnackBar(
          context,
          'اختر رمز PIN من أربعة أرقام غير 0000',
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
      showAppSnackBar(context, 'يرجى إدخال رمز التفعيل', type: AppSnackBarType.warning);
      return;
    }

    if (!widget.allowDemoSelection) {
      context.read<ActivationCubit>().authorizeCode(
        code: code,
        deviceName: device.isNotEmpty ? device : 'جهاز الكاشير 1',
      );
      return;
    }

    final pin = _pinController.text;
    if (!RegExp(r'^\d{4}$').hasMatch(pin) || pin == '0000') {
      showAppSnackBar(
        context,
        'اختر رمز PIN من أربعة أرقام غير 0000',
        type: AppSnackBarType.warning,
      );
      return;
    }

    context.read<ActivationCubit>().activate(
          code: code,
          deviceName: device.isNotEmpty ? device : 'جهاز الكاشير 1',
          preset: widget.allowDemoSelection ? _selectedPreset : null,
          ownerPin: pin,
        );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);

    return BlocConsumer<ActivationCubit, ActivationState>(
      listener: (context, state) {
        if (state is ActivationSuccess) {
          showAppSnackBar(
            context,
            'تم تفعيل نقطة البيع لـ "${state.merchant.businessName}" (${state.branch.name}) بنجاح!',
            type: AppSnackBarType.success,
          );
          context.go('/home');
        }
      },
      builder: (context, state) {
        final pendingLocalPin =
            !widget.allowDemoSelection &&
            state is ActivationAuthorizedPendingPin;
        return Scaffold(
          appBar: AppBar(
            title: const Text('تفعيل النشاط والجهاز التشغيلي'),
            centerTitle: true,
          ),
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: AppCard(
                  radius: AppRadius.lg,
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand tile & title
                      Center(
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: semantic.successContainer,
                            borderRadius: BorderRadius.circular(AppRadius.xl),
                          ),
                          child: Icon(
                            AppIcons.store,
                            size: 38,
                            color: semantic.success,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Center(
                        child: Text(
                          'ربط وتفعيل نقطة البيع بالفرع',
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
                              ? 'اختر رمز عرض لتجربة تفعيل نقطة البيع'
                              : 'أدخل رمز التفعيل الصادر من إدارة النشاط',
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
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: semantic.dangerContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(
                              color: semantic.danger.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(AppIcons.error, color: semantic.danger, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  state.message,
                                  style: TextStyle(
                                    color: semantic.dangerOnContainer,
                                    fontWeight: FontWeight.bold,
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
                        Text(
                          '1. نوع النشاط التجاري (Business Preset)',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'يضبط النظام وحدات القياس الافتراضية المناسبة لنشاطك دون تعقيد محاسبي',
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
                          'رموز تجريبية سريعة للاختبار:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: semantic.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ActionChip(
                              avatar: const Icon(AppIcons.cut, size: 16),
                              label: const Text('محل أقمشة وخياطة (ACT-GARMENT-2026)'),
                              onPressed: () => _fillDemo('ACT-GARMENT-2026', BusinessPreset.garmentSupplies),
                            ),
                            ActionChip(
                              avatar: const Icon(AppIcons.cart, size: 16),
                              label: const Text('سوبرماركت الخير (ACT-SUPERMARKET-2026)'),
                              onPressed: () => _fillDemo('ACT-SUPERMARKET-2026', BusinessPreset.supermarket),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],

                      if (!pendingLocalPin) ...[
                        // Input 1: Activation Code
                        Text(
                          widget.allowDemoSelection
                              ? '2. رمز التفعيل (Activation Code)'
                              : '1. رمز التفعيل أو اقتران المالك (ACT / OWN)',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _codeController,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            hintText: 'مثال: ACT-GARMENT-2026',
                            prefixIcon: Icon(AppIcons.activation),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),

                        // Input 2: Device Name
                        Text(
                          widget.allowDemoSelection
                              ? '3. اسم هذا الجهاز التشغيلي'
                              : '2. اسم هذا الجهاز',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _deviceController,
                          decoration: const InputDecoration(
                            hintText: 'مثال: جهاز الكاشير 1، POS شباك 2',
                            prefixIcon: Icon(AppIcons.database),
                          ),
                        ),
                        const SizedBox(height: 28),
                      ] else ...[
                        Container(
                          key: const Key('server-authorized-banner'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: semantic.successContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                state.registration.role == DeviceRole.owner
                                    ? 'تم التحقق من جهاز المالك بنجاح'
                                    : 'تم التحقق من الجهاز التشغيلي بنجاح',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: semantic.success,
                                ),
                              ),
                              const SizedBox(height: 4),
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
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      if (widget.allowDemoSelection || pendingLocalPin) ...[
                        Text(
                          widget.allowDemoSelection
                              ? '4. رمز PIN للمالك'
                              : 'أنشئ رمز PIN محلي للمالك',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: semantic.textPrimary,
                          ),
                        ),
                        if (pendingLocalPin) ...[
                          const SizedBox(height: 4),
                          Text(
                            'يُحفظ رمز PIN محلياً على هذا الجهاز فقط ولا يُرسل إلى الخادم.',
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        TextField(
                          controller: _pinController,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                          decoration: const InputDecoration(
                            labelText: 'رمز PIN للمالك',
                            hintText: 'أربعة أرقام',
                            prefixIcon: Icon(AppIcons.lock),
                          ),
                        ),
                        const SizedBox(height: 28),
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
                                  color: Theme.of(context).colorScheme.onPrimary,
                                ),
                              )
                            : Text(
                                pendingLocalPin
                                    ? 'حفظ رمز PIN وإتمام التفعيل'
                                    : widget.allowDemoSelection
                                    ? 'تفعيل الجهاز والبدء في التشغيل'
                                    : 'التحقق من رمز التفعيل',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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

  Widget _buildPresetGrid() {
    final semantic = AppSemanticColors.of(context);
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
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () {
                setState(() {
                  _selectedPreset = preset;
                });
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isSelected ? semantic.successContainer : semantic.cardBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: isSelected ? accent : semantic.cardBorder,
                    width: isSelected ? 2 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Radio<BusinessPreset>(
                      value: preset,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preset.nameArabic,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: isSelected ? accent : semantic.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            preset.descriptionArabic,
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
