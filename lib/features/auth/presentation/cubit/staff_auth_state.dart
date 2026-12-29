import 'package:equatable/equatable.dart';

import '../../domain/models/user_profile.dart';

class StaffAuthState extends Equatable {
  final UserProfile? activeUser;
  final bool isLocked;
  final bool isLoading;
  final String? errorMessage;

  const StaffAuthState({
    this.activeUser,
    this.isLocked = true,
    this.isLoading = false,
    this.errorMessage,
  });

  StaffAuthState copyWith({
    UserProfile? activeUser,
    bool? isLocked,
    bool? isLoading,
    String? errorMessage,
    bool clearActiveUser = false,
  }) {
    return StaffAuthState(
      activeUser: clearActiveUser ? null : activeUser ?? this.activeUser,
      isLocked: isLocked ?? this.isLocked,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [activeUser, isLocked, isLoading, errorMessage];
}
