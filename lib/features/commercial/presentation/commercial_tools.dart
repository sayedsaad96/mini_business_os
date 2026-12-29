import 'package:material_ui/material_ui.dart';

import '../../../app/app_strings.dart';
import '../../../core/design/app_icons.dart';
import '../../auth/domain/models/app_capability.dart';
import '../../products/presentation/screens/replacement_pricing_screen.dart';
import '../../purchases/presentation/screens/purchase_planner_screen.dart';
import '../../sales/presentation/widgets/missed_demand_screen.dart';
import '../domain/feature_access.dart';
import 'feature_gate.dart';

class CommercialTools extends StatelessWidget {
  const CommercialTools({super.key});
  @override
  Widget build(BuildContext context) {
    if (!CommercialScope.configured) return const SizedBox.shrink();
    Widget link(
      ValueFeature feature,
      AppCapability capability,
      IconData icon,
      String title,
      Widget Function(CommercialScope) page,
    ) {
      return FeatureGate(
        feature: feature,
        capability: capability,
        builder: (context, scope) => OutlinedButton.icon(
            icon: Icon(icon),
            label: Text(title),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => FeatureGate(
                    feature: feature,
                    capability: capability,
                    hidden: Scaffold(
                      appBar: AppBar(),
                      body: Center(
                        child: Text(
                          context.tr(
                            'جارٍ التحقق من صلاحية الوصول',
                            'Checking access',
                          ),
                        ),
                      ),
                    ),
                    builder: (_, active) => page(active),
                  ),
                ),
              );
            },
          ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
        link(
          ValueFeature.lostSales,
          AppCapability.viewReports,
          AppIcons.sales,
          context.tr('المبيعات الضائعة', 'Missed sales'),
          (s) => MissedDemandScreen(scope: s),
        ),
        link(
          ValueFeature.replacementCost,
          AppCapability.manageProducts,
          AppIcons.price,
          context.tr('تكلفة التعويض', 'Replacement cost'),
          (s) => ReplacementPricingScreen(scope: s),
        ),
        link(
          ValueFeature.purchasePlanner,
          AppCapability.createPurchase,
          AppIcons.cart,
          context.tr('سلة الشراء', 'Purchase planner'),
          (s) => PurchasePlannerScreen(scope: s),
        ),
      ],
    ),
    );
  }
}
