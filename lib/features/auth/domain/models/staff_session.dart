import 'package:flutter/foundation.dart';

@immutable
class StaffSession {
  const StaffSession({
    required this.id,
    required this.userId,
    required this.merchantId,
    required this.branchId,
    required this.deviceId,
  });
  final String id;
  final String userId;
  final String merchantId;
  final String branchId;
  final String deviceId;
}
