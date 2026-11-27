import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/config/activation_mode.dart';
import '../../../../core/config/server_config.dart';
import '../../../../core/di/injection.dart';
import '../../domain/models/business_preset.dart';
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
        body: const Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                productionActivationUnavailableMessage,
                textAlign: TextAlign.center,
              ),
            ),
          ),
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
    final code = _codeController.text.trim();
    final device = _deviceController.text.trim();

    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى إدخال رمز التفعيل')),
      );
      return;
    }

    final pin = _pinController.text;
    if (!RegExp(r'^\d{4}$').hasMatch(pin) || pin == '0000') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اختر رمز PIN من أربعة أرقام غير 0000')),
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
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return BlocConsumer<ActivationCubit, ActivationState>(
      listener: (context, state) {
        if (state is ActivationSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppTheme.emeraldAction,
              content: Text(
                'تم تفعيل نقطة البيع لـ "${state.merchant.businessName}" (${state.branch.name}) بنجاح!',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          );
          context.go('/home');
        }
      },
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('تفعيل النشاط والجهاز التشغيلي'),
            centerTitle: true,
          ),
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header Icon & Title
                      const Center(
                        child: Icon(
                          Icons.verified_user_rounded,
                          size: 56,
                          color: AppTheme.emeraldAction,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Center(
                        child: Text(
                          'ربط وتفعيل نقطة البيع بالفرع',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Center(
                        child: Text(
                          widget.allowDemoSelection
                              ? 'اختر رمز عرض لتجربة تفعيل نقطة البيع'
                              : 'أدخل رمز التفعيل الصادر من إدارة النشاط',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.slateSecondary, fontSize: 13),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Failure Alert Banner
                      if (state is ActivationFailure) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.roseLight,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppTheme.roseDanger),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline, color: AppTheme.roseDanger),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  state.message,
                                  style: const TextStyle(color: AppTheme.roseDanger, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Business Presets Selector (demo builds resolve the
                      // preset locally; production gets it from the server).
                      if (widget.allowDemoSelection) ...[
                        const Text(
                          '1. نوع النشاط التجاري (Business Preset)',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'يضبط النظام وحدات القياس الافتراضية المناسبة لنشاطك دون تعقيد محاسبي',
                          style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                        ),
                        const SizedBox(height: 10),
                        _buildPresetGrid(isDesktop),
                        const SizedBox(height: 20),

                        // Demo Quick Fill Chips
                        const Text(
                          'رموز تجريبية سريعة للاختبار:',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.slateSecondary),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.content_cut, size: 16),
                              label: const Text('محل أقمشة وخياطة (ACT-GARMENT-2026)'),
                              onPressed: () => _fillDemo('ACT-GARMENT-2026', BusinessPreset.garmentSupplies),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.shopping_cart, size: 16),
                              label: const Text('سوبرماركت الخير (ACT-SUPERMARKET-2026)'),
                              onPressed: () => _fillDemo('ACT-SUPERMARKET-2026', BusinessPreset.supermarket),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Input 1: Activation Code
                      Text(
                        widget.allowDemoSelection
                            ? '2. رمز التفعيل (Activation Code)'
                            : '1. رمز التفعيل (Activation Code)',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _codeController,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          hintText: 'مثال: ACT-GARMENT-2026',
                          prefixIcon: Icon(Icons.vpn_key_rounded),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Input 2: Device Name
                      Text(
                        widget.allowDemoSelection
                            ? '3. اسم هذا الجهاز التشغيلي'
                            : '2. اسم هذا الجهاز التشغيلي',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _deviceController,
                        decoration: const InputDecoration(
                          hintText: 'مثال: جهاز الكاشير 1، POS شباك 2',
                          prefixIcon: Icon(Icons.computer_rounded),
                        ),
                      ),
                      const SizedBox(height: 28),

                      Text(
                        widget.allowDemoSelection
                            ? '4. رمز PIN للمالك'
                            : '3. رمز PIN للمالك',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _pinController,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                        decoration: const InputDecoration(labelText: 'رمز PIN للمالك', hintText: 'أربعة أرقام', prefixIcon: Icon(Icons.lock_outline)),
                      ),
                      const SizedBox(height: 28),
                      // Submit Activation Button
                      ElevatedButton(
                        onPressed: state is ActivationLoading ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: state is ActivationLoading
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                              )
                            : const Text(
                                'تفعيل الجهاز والبدء في التشغيل',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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

  Widget _buildPresetGrid(bool isDesktop) {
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
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                setState(() {
                  _selectedPreset = preset;
                });
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isSelected ? AppTheme.emeraldLight : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected ? AppTheme.emeraldAction : const Color(0xFFE2E8F0),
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
                            color: isSelected ? AppTheme.emeraldAction : AppTheme.slatePrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          preset.descriptionArabic,
                          style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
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
