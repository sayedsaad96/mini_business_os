import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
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
      emit(
        state.copyWith(
          errorMessage: l10n(
            'أدخل رمز PIN من أربعة أرقام',
            'Enter a 4-digit PIN',
          ),
        ),
      );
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
          errorMessage: success
              ? null
              : l10n('رمز PIN غير صحيح', 'Incorrect PIN'),
        ),
      );
      return success;
    } on StaffHandoffBlocked {
      return _showError(
        l10n(
          'أغلق الوردية الحالية واعتمد فرق النقدية قبل تبديل الموظف',
          'Close the current shift and approve any cash variance before switching staff',
        ),
      );
    } on PinTemporarilyBlocked catch (error) {
      return _showError(pinCooldownMessage(error.retryAfter));
    } catch (_) {
      return _showError(
        l10n(
          'تعذر تسجيل الدخول، يرجى المحاولة مرة أخرى',
          'Unable to sign in. Please try again',
        ),
      );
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
          errorMessage: success
              ? null
              : l10n('رمز PIN غير صحيح', 'Incorrect PIN'),
        ),
      );
      return success;
    } on StaffHandoffBlocked {
      return _showError(
        l10n(
          'هذه الوردية تخص موظفًا آخر',
          'This shift belongs to another staff member',
        ),
      );
    } on PinTemporarilyBlocked catch (error) {
      return _showError(pinCooldownMessage(error.retryAfter));
    } catch (_) {
      return _showError(
        l10n(
          'تعذر تسجيل الدخول، يرجى المحاولة مرة أخرى',
          'Unable to sign in. Please try again',
        ),
      );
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
