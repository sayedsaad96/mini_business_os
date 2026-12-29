import 'package:equatable/equatable.dart';

import '../../domain/models/policy_limit.dart';
import '../../domain/models/user_role.dart';

class PolicySettingsState extends Equatable {
  final Map<UserRole, PolicyLimit> policies;
  final bool isLoading;
  final String? errorMessage;
  final bool isSaved;

  const PolicySettingsState({
    this.policies = const {},
    this.isLoading = false,
    this.errorMessage,
    this.isSaved = false,
  });

  PolicySettingsState copyWith({
    Map<UserRole, PolicyLimit>? policies,
    bool? isLoading,
    String? errorMessage,
    bool? isSaved,
  }) {
    return PolicySettingsState(
      policies: policies ?? this.policies,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      isSaved: isSaved ?? false,
    );
  }

  @override
  List<Object?> get props => [policies, isLoading, errorMessage, isSaved];
}
