import 'package:drift/drift.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/posting/posting_context.dart';

/// Supplies attribution only in tests which exercise invoice accounting or stock.
class FixtureCheckoutAuthorization implements CheckoutAuthorization {
  FixtureCheckoutAuthorization(this.db);

  final AppDatabase db;

  @override
  String captureSession() => 'fixture-session';

  @override
  Future<PostingContext> authorizeCheckout({
    required String merchantId,
    required String branchId,
    required String sessionId,
    String? cashierId,
    String? deviceId,
  }) async {
    if (deviceId == null) {
      deviceId = 'fixture-device:$branchId';
      await db
          .into(db.devices)
          .insert(
            DevicesCompanion.insert(
              id: deviceId,
              merchantId: merchantId,
              branchId: Value(branchId),
              deviceName: 'Fixture register',
              platform: 'test',
              isActive: const Value(false),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    return PostingContext(
      merchantId: merchantId,
      branchId: branchId,
      deviceId: deviceId,
      writerEpoch: 1,
      actorId: cashierId ?? 'system',
      sessionId: sessionId,
    );
  }

  @override
  Future<bool> authorizeCheckoutRequest(
    PostingRequest request,
    PostingContext context,
  ) async => false;

  @override
  void verifyCurrentSession(PostingContext context) {}
}
