import 'package:integration_test/integration_test.dart';

import '../test/features/activation/business_catalog_journey_test.dart'
    as journey;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  journey.main();
}
