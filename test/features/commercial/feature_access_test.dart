import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/core/config/server_config.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';

import '../../support/licence_fixture.dart';

void main() {
  test('only an offline demo build grants local tools by default', () {
    const enabled = bool.fromEnvironment(
      'MBOS_VALUE_PILOT',
      defaultValue: true,
    );
    final localDemo = buildActivationMode.allowsDemo && !isServerConfigured;
    expect(CommercialScope.pilot, localDemo && enabled);
    // Without a registered licence client, production must stay closed.
    expect(CommercialScope.configured, localDemo && enabled);
  });

  test('plan, role and rollout are independent; unknown or unsigned features are denied', () {
    final key = TestLicenceKey();
    final payload = licencePayload();
    final old = key.verifier.verify(key.sign(payload));
    final licence = key.verifier.verify(
      key.sign({
        ...payload,
        'value_features': ['lost_sales', 'unknown'],
      }),
    );
    expect(old.valueFeatures, isEmpty);
    expect(licence.valueFeatures, contains('lost_sales'));
    bool check(
      ValueFeature feature,
      AppCapability cap,
      bool staff,
      bool enabled,
    ) => canUse(
      feature,
      cap,
      licence.valueFeatures,
      staffAllowed: staff,
      enabled: enabled,
    );
    expect(
      check(ValueFeature.lostSales, AppCapability.createSale, true, true),
      isTrue,
    );
    expect(
      check(ValueFeature.lostSales, AppCapability.createSale, true, false),
      isFalse,
    );
    expect(
      check(ValueFeature.lostSales, AppCapability.viewReports, false, true),
      isFalse,
    );
    expect(
      check(
        ValueFeature.replacementCost,
        AppCapability.viewProfitReports,
        true,
        true,
      ),
      isFalse,
    );
    expect(
      check(
        ValueFeature.purchasePlanner,
        AppCapability.createPurchase,
        true,
        true,
      ),
      isFalse,
    );
  });
}
