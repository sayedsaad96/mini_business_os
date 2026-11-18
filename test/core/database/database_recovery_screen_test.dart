import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';

void main() {
  testWidgets(
    'an unknown legacy database opens recovery instead of activation',
    (tester) async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(
          setup: (sqlite) {
            sqlite.execute('CREATE TABLE unknown_legacy_table (id INTEGER)');
            sqlite.execute('PRAGMA user_version = 1');
          },
        ),
      );
      addTearDown(database.close);
      await setupInjection(testDb: database);
      final router = createAppRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      expect(find.text('تعذّر ترقية قاعدة البيانات'), findsOneWidget);
      expect(find.text('تفعيل الجهاز والبدء في التشغيل'), findsNothing);
    },
  );
}
