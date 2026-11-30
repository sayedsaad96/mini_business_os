import '../models/staff_session.dart';
import '../models/user_profile.dart';
import '../models/user_role.dart';

class StaffHandoffBlocked implements Exception {
  const StaffHandoffBlocked();
}

abstract class StaffAuthService {
  UserProfile? get activeUser;
  bool get isLocked;
  StaffSession? get activeSession;

  Stream<UserProfile?> get activeUserStream;
  Stream<bool> get lockStatusStream;

  Future<bool> switchActiveUser({required String userId, required String pin});

  void lockSession();

  Future<bool> unlockSession(String pin);

  Future<UserProfile?> verifyOverridePin({
    required String merchantId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  });
}
