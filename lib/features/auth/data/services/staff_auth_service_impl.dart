import 'dart:async';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/staff_repository.dart';
import '../../domain/services/staff_auth_service.dart';

class StaffAuthServiceImpl implements StaffAuthService {
  final StaffRepository _staffRepository;

  UserProfile? _activeUser;
  bool _isLocked = false;

  final _userController = StreamController<UserProfile?>.broadcast();
  final _lockController = StreamController<bool>.broadcast();

  StaffAuthServiceImpl({required StaffRepository staffRepository})
      : _staffRepository = staffRepository;

  @override
  UserProfile? get activeUser => _activeUser;

  @override
  bool get isLocked => _isLocked;

  @override
  Stream<UserProfile?> get activeUserStream => _userController.stream;

  @override
  Stream<bool> get lockStatusStream => _lockController.stream;

  @override
  void setActiveUser(UserProfile user) {
    _activeUser = user;
    _isLocked = false;
    _userController.add(_activeUser);
    _lockController.add(_isLocked);
  }

  @override
  Future<bool> switchActiveUser({
    required String userId,
    required String pin,
  }) async {
    final isValid = await _staffRepository.verifyStaffPin(id: userId, pin: pin);
    if (!isValid) return false;

    final user = await _staffRepository.getStaffById(userId);
    if (user == null || !user.isActive) return false;

    setActiveUser(user);
    return true;
  }

  @override
  void lockSession() {
    _isLocked = true;
    _lockController.add(_isLocked);
  }

  @override
  Future<bool> unlockSession(String pin) async {
    if (_activeUser == null) return false;
    final isValid = await _staffRepository.verifyStaffPin(
      id: _activeUser!.id,
      pin: pin,
    );
    if (isValid) {
      _isLocked = false;
      _lockController.add(_isLocked);
      return true;
    }
    return false;
  }

  @override
  Future<UserProfile?> verifyOverridePin({
    required String merchantId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  }) async {
    return _staffRepository.verifyAnyManagerOrOwnerPin(
      merchantId: merchantId,
      pin: pin,
      minimumRole: minimumRole,
    );
  }

  void dispose() {
    _userController.close();
    _lockController.close();
  }
}
