import 'package:flutter_bloc/flutter_bloc.dart';
import '../../domain/models/policy_limit.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/policy_repository.dart';
import 'policy_settings_state.dart';

class PolicySettingsCubit extends Cubit<PolicySettingsState> {
  final PolicyRepository _policyRepository;

  PolicySettingsCubit({required PolicyRepository policyRepository})
      : _policyRepository = policyRepository,
        super(const PolicySettingsState());

  Future<void> loadPolicies(String merchantId) async {
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      final list = await _policyRepository.getAllPolicies(merchantId: merchantId);
      final map = <UserRole, PolicyLimit>{};
      for (final p in list) {
        map[p.role] = p;
      }
      emit(state.copyWith(policies: map, isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: 'فشل تحميل سياسات الصلاحيات: $e'));
    }
  }

  Future<bool> savePolicy(PolicyLimit policy) async {
    emit(state.copyWith(isLoading: true, errorMessage: null, isSaved: false));
    try {
      await _policyRepository.savePolicy(policy);
      final map = Map<UserRole, PolicyLimit>.from(state.policies);
      map[policy.role] = policy;
      emit(state.copyWith(policies: map, isLoading: false, isSaved: true));
      return true;
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: 'فشل حفظ السياسة: $e'));
      return false;
    }
  }
}
