import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';

void main() {
  testWidgets('MiniBusinessOSApp renders and navigates to home shell', (WidgetTester tester) async {
    final testDb = AppDatabase.forTesting(NativeDatabase.memory());
    await setupInjection(testDb: testDb);

    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();

    // Verify Arabic header and the 5 core business actions render
    expect(find.text('Mini Business OS'), findsWidgets);
    expect(find.text('بعت'), findsOneWidget);
    expect(find.text('اشتريت'), findsOneWidget);
    expect(find.text('قبضت'), findsOneWidget);
    expect(find.text('دفعت'), findsOneWidget);
    expect(find.text('صرفت'), findsOneWidget);

    await testDb.close();
  });
}
