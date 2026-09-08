import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'app_theme.dart';

final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const SplashScreen(),
    ),
    GoRoute(
      path: '/activation',
      builder: (context, state) => const ActivationScreen(),
    ),
    GoRoute(
      path: '/home',
      builder: (context, state) => const MerchantHomeScreen(),
    ),
  ],
);

/// Splash / Bootstrap screen to determine activation state
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkInitialState();
  }

  Future<void> _checkInitialState() async {
    await Future.delayed(const Duration(milliseconds: 300));
    if (mounted) {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.storefront_rounded, size: 64, color: AppTheme.slatePrimary),
            SizedBox(height: 16),
            Text(
              'Mini Business OS',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
            ),
            SizedBox(height: 8),
            Text('نظام التشغيل التجاري الخفيف', style: TextStyle(color: AppTheme.slateSecondary)),
            SizedBox(height: 24),
            CircularProgressIndicator(strokeWidth: 2.5),
          ],
        ),
      ),
    );
  }
}

/// Placeholder for Phase 1 Activation flow
class ActivationScreen extends StatelessWidget {
  const ActivationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تفعيل النشاط التجاري')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.qr_code_scanner_rounded, size: 72, color: AppTheme.emeraldAction),
              const SizedBox(height: 16),
              const Text(
                'تفعيل الجهاز التشغيلي',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'أدخل رمز التفعيل الممنوح من إدارة المنصة لتفعيل نقطة البيع والربط بالفرع.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.slateSecondary),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () => context.go('/home'),
                icon: const Icon(Icons.check),
                label: const Text('المتابعة للشاشة الرئيسية'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Merchant Operational Home Shell with Arabic-first UI and the 5 Core Business Actions
class MerchantHomeScreen extends StatelessWidget {
  const MerchantHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.store_rounded, color: Colors.white),
            SizedBox(width: 10),
            Text('Mini Business OS', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, color: Color(0xFF34D399), size: 10),
                SizedBox(width: 6),
                Text('الفرع متصل • محلي', style: TextStyle(color: Colors.white, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Owner Pulse / Today Snapshot Header
              const Text(
                'نبض النشاط اليوم (Owner Pulse)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
              ),
              const SizedBox(height: 12),
              _buildPulseCards(isDesktop),
              const SizedBox(height: 24),

              // The 5 Core Actions: بعت، اشتريت، قبضت، دفعت، صرفت
              const Text(
                'العمليات الأساسية',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
              ),
              const SizedBox(height: 12),
              _buildCoreActionButtons(context, isDesktop),
              const SizedBox(height: 24),

              // Decision / Attention items placeholder
              _buildAttentionCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPulseCards(bool isDesktop) {
    final cards = [
      _PulseItem(title: 'مبيعات اليوم', value: '0.00 ج.م', icon: Icons.point_of_sale, color: AppTheme.emeraldAction),
      _PulseItem(title: 'المقبوض اليوم', value: '0.00 ج.م', icon: Icons.savings_outlined, color: AppTheme.emeraldAction),
      _PulseItem(title: 'ليا عند العملاء', value: '0.00 ج.م', icon: Icons.account_balance_wallet, color: AppTheme.amberWarning),
      _PulseItem(title: 'عليا للموردين', value: '0.00 ج.م', icon: Icons.local_shipping_outlined, color: AppTheme.roseDanger),
    ];

    if (isDesktop) {
      return Row(
        children: cards.map((c) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: c))).toList(),
      );
    } else {
      return GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        childAspectRatio: 1.6,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: cards,
      );
    }
  }

  Widget _buildCoreActionButtons(BuildContext context, bool isDesktop) {
    final actions = [
      _ActionButton(title: 'بعت', subtitle: 'تسجيل بيع جديد', icon: Icons.shopping_cart_checkout, color: AppTheme.emeraldAction),
      _ActionButton(title: 'اشتريت', subtitle: 'فاتورة مشتريات', icon: Icons.add_shopping_cart, color: const Color(0xFF0284C7)),
      _ActionButton(title: 'قبضت', subtitle: 'تحصيل من عميل', icon: Icons.arrow_downward_rounded, color: const Color(0xFF0D9488)),
      _ActionButton(title: 'دفعت', subtitle: 'سداد لمورد', icon: Icons.arrow_upward_rounded, color: AppTheme.amberWarning),
      _ActionButton(title: 'صرفت', subtitle: 'تسجيل مصروف', icon: Icons.receipt_long, color: AppTheme.roseDanger),
    ];

    if (isDesktop) {
      return Row(
        children: actions.map((a) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: a))).toList(),
      );
    } else {
      return Column(
        children: actions.map((a) => Padding(padding: const EdgeInsets.only(bottom: 8), child: a)).toList(),
      );
    }
  }

  Widget _buildAttentionCard() {
    return Card(
      color: AppTheme.amberLight,
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: AppTheme.amberWarning, size: 28),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'مركز القرارات (Decision Inbox)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF92400E)),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'لا توجد استثناءات أو موافقات معلقة حالياً. جاهز لبدء العمليات التشغيلية.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF78350F)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PulseItem extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _PulseItem({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;

  const _ActionButton({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.3), width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('عملية "$title" — سيتم تفعيلها في المراحل القادمة'),
              duration: const Duration(seconds: 1),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.slateSecondary.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}
