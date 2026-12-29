import 'package:equatable/equatable.dart';

import '../../domain/models/user_profile.dart';

class StaffManagementState extends Equatable {
  final List<UserProfile> staff;
  final bool isLoading;
  final String? errorMessage;
  final bool isSuccess;

  const StaffManagementState({
    this.staff = const [],
    this.isLoading = false,
    this.errorMessage,
    this.isSuccess = false,
  });

  StaffManagementState copyWith({
    List<UserProfile>? staff,
    bool? isLoading,
    String? errorMessage,
    bool? isSuccess,
  }) {
    return StaffManagementState(
      staff: staff ?? this.staff,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      isSuccess: isSuccess ?? false,
    );
  }

  @override
  List<Object?> get props => [staff, isLoading, errorMessage, isSuccess];
}
