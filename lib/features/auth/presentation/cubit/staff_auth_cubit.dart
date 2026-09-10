import 'package:flutter_bloc/flutter_bloc.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/services/staff_auth_service.dart';
import 'staff_auth_state.dart';

class StaffAuthCubit extends Cubit<StaffAuthState> {
  final StaffAuthService _authService;

  StaffAuthCubit({required StaffAuthService authService})
      : _authService = authService,
        super(StaffAuthState(
          activeUser: authService.activeUser,
          isLocked: authService.isLocked,
        ));

  void setActiveUser(UserProfile user) {
    _authService.setActiveUser(user);
    emit(state.copyWith(activeUser: user, isLocked: false));
  }

  Future<bool> switchUser(String userId, String pin) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    final success = await _authService.switchActiveUser(userId: userId, pin: pin);
    if (success) {
      emit(state.copyWith(
        activeUser: _authService.activeUser,
        isLocked: false,
        isLoading: false,
      ));
      return true;
    } else {
      emit(state.copyWith(
        isLoading: false,
        errorMessage: 'رمز PIN غير صحيح',
      ));
      return false;
    }
  }

  void lockSession() {
    _authService.lockSession();
    emit(state.copyWith(isLocked: true));
  }

  Future<bool> unlockSession(String pin) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    final success = await _authService.unlockSession(pin);
    if (success) {
      emit(state.copyWith(isLocked: false, isLoading: false));
      return true;
    } else {
      emit(state.copyWith(
        isLoading: false,
        errorMessage: 'رمز PIN غير صحيح',
      ));
      return false;
    }
  }
}
