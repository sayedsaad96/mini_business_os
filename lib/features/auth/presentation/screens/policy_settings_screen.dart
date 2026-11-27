import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/policy_limit.dart';
import '../../domain/models/user_role.dart';
import '../cubit/policy_settings_cubit.dart';
import '../cubit/policy_settings_state.dart';

class PolicySettingsScreen extends StatefulWidget {
  final String merchantId;

  const PolicySettingsScreen({
    super.key,
    required this.merchantId,
  });

  @override
  State<PolicySettingsScreen> createState() => _PolicySettingsScreenState();
}

class _PolicySettingsScreenState extends State<PolicySettingsScreen> {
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

  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    context.read<PolicySettingsCubit>().loadPolicies(widget.merchantId);
  }

  void _initFields(Map<UserRole, PolicyLimit> policies) {
    if (_isInitialized) return;
    _isInitialized = true;

    final cashier = policies[UserRole.cashier] ??
        PolicyLimit.defaultsFor(merchantId: widget.merchantId, role: UserRole.cashier);
    _cashierDiscountCtrl.text = cashier.maxDiscountPercent.toString();
    _cashierRefundCtrl.text = (cashier.maxRefundAmount.minorUnits ~/ 100).toString();
    _cashierExpenseCtrl.text = (cashier.maxExpenseAmount.minorUnits ~/ 100).toString();
    _cashierVarianceCtrl.text = (cashier.maxShiftVariance.minorUnits ~/ 100).toString();
    _cashierCanEditPrice = cashier.canEditPrice;
    _cashierCanCancel = cashier.canCancelInvoice;

    final manager = policies[UserRole.manager] ??
        PolicyLimit.defaultsFor(merchantId: widget.merchantId, role: UserRole.manager);
    _managerDiscountCtrl.text = manager.maxDiscountPercent.toString();
    _managerRefundCtrl.text = (manager.maxRefundAmount.minorUnits ~/ 100).toString();
    _managerExpenseCtrl.text = (manager.maxExpenseAmount.minorUnits ~/ 100).toString();
    _managerEmergencyCapCtrl.text = manager.emergencyManagerCapPercent.toString();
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
    final cubit = context.read<PolicySettingsCubit>();

    final cashierPolicy = PolicyLimit(
      id: 'policy-cashier-${widget.merchantId}',
      merchantId: widget.merchantId,
      role: UserRole.cashier,
      maxDiscountPercent: int.tryParse(_cashierDiscountCtrl.text.trim()) ?? 5,
      maxRefundAmount: Money((int.tryParse(_cashierRefundCtrl.text.trim()) ?? 500) * 100),
      maxExpenseAmount: Money((int.tryParse(_cashierExpenseCtrl.text.trim()) ?? 300) * 100),
      maxShiftVariance: Money((int.tryParse(_cashierVarianceCtrl.text.trim()) ?? 100) * 100),
      emergencyManagerCapPercent: 0,
      canEditPrice: _cashierCanEditPrice,
      canCancelInvoice: _cashierCanCancel,
    );

    final managerPolicy = PolicyLimit(
      id: 'policy-manager-${widget.merchantId}',
      merchantId: widget.merchantId,
      role: UserRole.manager,
      maxDiscountPercent: int.tryParse(_managerDiscountCtrl.text.trim()) ?? 10,
      maxRefundAmount: Money((int.tryParse(_managerRefundCtrl.text.trim()) ?? 3000) * 100),
      maxExpenseAmount: Money((int.tryParse(_managerExpenseCtrl.text.trim()) ?? 2000) * 100),
      maxShiftVariance: const Money(50000),
      emergencyManagerCapPercent: int.tryParse(_managerEmergencyCapCtrl.text.trim()) ?? 12,
      canEditPrice: _managerCanEditPrice,
      canCancelInvoice: _managerCanCancel,
    );

    await cubit.savePolicy(cashierPolicy);
    await cubit.savePolicy(managerPolicy);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم حفظ وتطبيق سياسات الصلاحيات بنجاح'),
          backgroundColor: AppTheme.emeraldAction,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سياسات وحدود الصلاحيات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          centerTitle: false,
        ),
        body: BlocConsumer<PolicySettingsCubit, PolicySettingsState>(
          listener: (context, state) {
            if (state.policies.isNotEmpty) {
              _initFields(state.policies);
            }
          },
          builder: (context, state) {
            if (state.isLoading && !_isInitialized) {
              return const Center(child: CircularProgressIndicator());
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSectionHeader('صلاحيات الكاشير', Icons.point_of_sale_rounded, AppTheme.emeraldAction),
                  const SizedBox(height: 12),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            controller: _cashierDiscountCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'أقصى نسبة خصم مسموحة (%)',
                              suffixText: '%',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _cashierRefundCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'أقصى رد نقدي لمرتجع دون موافقة (ج.م)',
                              suffixText: 'ج.م',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _cashierExpenseCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'أقصى مصروف نقدي دون موافقة (ج.م)',
                              suffixText: 'ج.م',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _cashierVarianceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'أقصى عجز وردية مسموح به دون موافقة (ج.م)',
                              suffixText: 'ج.م',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  _buildSectionHeader('صلاحيات المدير', Icons.admin_panel_settings_rounded, AppTheme.slatePrimary),
                  const SizedBox(height: 12),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            controller: _managerDiscountCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'سقف موافقة الخصم للمدير (%)',
                              suffixText: '%',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _managerRefundCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'سقف موافقة المرتجع للمدير (ج.م)',
                              suffixText: 'ج.م',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _managerExpenseCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'سقف موافقة المصروف للمدير (ج.م)',
                              suffixText: 'ج.م',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _managerEmergencyCapCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'سقف الطوارئ للمدير (Emergency Cap %)',
                              helperText: 'يسمح بتجاوز الخصم حتى هذه النسبة مع توثيق كطوارئ',
                              suffixText: '%',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),

                  ElevatedButton.icon(
                    onPressed: _savePolicies,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('حفظ السياسات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      ],
    );
  }
}
