import 'package:integration_test/integration_test.dart';

import '../test/features/commercial/commercial_navigation_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  commercialJourney(desktop: true);
}
