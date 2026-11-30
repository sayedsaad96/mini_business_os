import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/models/pin_temporarily_blocked.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/services/staff_auth_service.dart';
import '../pin_cooldown_message.dart';
import 'staff_auth_state.dart';

class StaffAuthCubit extends Cubit<StaffAuthState> {
  final StaffAuthService _authService;
  late final StreamSubscription<UserProfile?> _userSubscription;
  late final StreamSubscription<bool> _lockSubscription;

  StaffAuthCubit(this._authService)
    : super(
        StaffAuthState(
          activeUser: _authService.activeUser,
          isLocked: _authService.isLocked,
        ),
      ) {
    _userSubscription = _authService.activeUserStream.listen((user) {
      emit(state.copyWith(activeUser: user, clearActiveUser: user == null));
    });
    _lockSubscription = _authService.lockStatusStream.listen((locked) {
      emit(state.copyWith(isLocked: locked));
    });
  }

  Future<bool> switchUser(String userId, String pin) async {
    if (state.isLoading) return false;
    if (userId.isEmpty || !RegExp(r'^\d{4}$').hasMatch(pin)) {
      emit(state.copyWith(errorMessage: 'أدخل رمز PIN من أربعة أرقام'));
      return false;
    }
    emit(state.copyWith(isLoading: true));
    try {
      final success = await _authService.switchActiveUser(
        userId: userId,
        pin: pin,
      );
      emit(
        state.copyWith(
          activeUser: _authService.activeUser,
          isLocked: _authService.isLocked,
          isLoading: false,
          errorMessage: success ? null : 'رمز PIN غير صحيح',
        ),
      );
      return success;
    } on StaffHandoffBlocked {
      return _showError('أغلق الوردية الحالية واعتمد فرق النقدية قبل تبديل الموظف');
    } on PinTemporarilyBlocked catch (error) {
      return _showError(pinCooldownMessage(error.retryAfter));
    } catch (_) {
      return _showError('تعذر تسجيل الدخول، يرجى المحاولة مرة أخرى');
    }
  }

  void lockSession() {
    _authService.lockSession();
    emit(state.copyWith(isLocked: _authService.isLocked));
  }

  Future<bool> unlockSession(String pin) async {
    if (state.isLoading) return false;
    emit(state.copyWith(isLoading: true));
    try {
      final success = await _authService.unlockSession(pin);
      emit(
        state.copyWith(
          isLocked: _authService.isLocked,
          isLoading: false,
          errorMessage: success ? null : 'رمز PIN غير صحيح',
        ),
      );
      return success;
    } on StaffHandoffBlocked {
      return _showError('هذه الوردية تخص موظفًا آخر');
    } on PinTemporarilyBlocked catch (error) {
      return _showError(pinCooldownMessage(error.retryAfter));
    } catch (_) {
      return _showError('تعذر تسجيل الدخول، يرجى المحاولة مرة أخرى');
    }
  }

  bool _showError(String message) {
    if (!isClosed) {
      emit(state.copyWith(isLoading: false, errorMessage: message));
    }
    return false;
  }

  @override
  Future<void> close() async {
    await _userSubscription.cancel();
    await _lockSubscription.cancel();
    return super.close();
  }
}
