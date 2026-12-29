import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/app_locale_state.dart';
import '../../domain/models/policy_limit.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/policy_repository.dart';
import 'policy_settings_state.dart';

class PolicySettingsCubit extends Cubit<PolicySettingsState> {
  final PolicyRepository _policyRepository;

  PolicySettingsCubit(this._policyRepository)
    : super(const PolicySettingsState());

  Future<void> loadPolicies(String merchantId) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      final list = await _policyRepository.getAllPolicies(
        merchantId: merchantId,
      );
      final map = <UserRole, PolicyLimit>{};
      for (final p in list) {
        map[p.role] = p;
      }
      emit(state.copyWith(policies: map, isLoading: false));
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'فشل تحميل سياسات الصلاحيات: $e',
            'Failed to load permission policies: $e',
          ),
        ),
      );
    }
  }

  Future<bool> savePolicy(PolicyLimit policy) async {
    return savePolicies([policy]);
  }

  Future<bool> savePolicies(List<PolicyLimit> policies) async {
    emit(state.copyWith(isLoading: true, errorMessage: null, isSaved: false));
    try {
      await _policyRepository.savePolicies(policies);
      final map = Map<UserRole, PolicyLimit>.from(state.policies);
      for (final policy in policies) {
        map[policy.role] = policy;
      }
      emit(state.copyWith(policies: map, isLoading: false, isSaved: true));
      return true;
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: l10n(
            'فشل حفظ السياسة: $e',
            'Failed to save policy: $e',
          ),
        ),
      );
      return false;
    }
  }
}
