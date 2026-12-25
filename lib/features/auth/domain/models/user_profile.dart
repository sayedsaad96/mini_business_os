import 'user_role.dart';

class UserProfile {
  final String id;
  final String merchantId;
  final String? branchId;
  final String name;
  final UserRole role;
  final bool isActive;
  final bool needsPinEnrollment;
  final bool mustChangePin;
  final List<String> branchIds;
  final DateTime createdAt;

  const UserProfile({
    required this.id,
    required this.merchantId,
    this.branchId,
    required this.name,
    required this.role,
    required this.isActive,
    this.needsPinEnrollment = false,
    this.mustChangePin = false,
    this.branchIds = const [],
    required this.createdAt,
  });

  bool get isOwner => role == UserRole.owner;
  bool get isManager => role == UserRole.manager;
  bool get isCashier => role == UserRole.cashier;
  bool get isAllBranches => branchId == null || branchId!.isEmpty;

  UserProfile copyWith({
    String? id,
    String? merchantId,
    String? branchId,
    String? name,
    UserRole? role,
    bool? isActive,
    bool? needsPinEnrollment,
    bool? mustChangePin,
    List<String>? branchIds,
    DateTime? createdAt,
  }) {
    return UserProfile(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      branchId: branchId ?? this.branchId,
      name: name ?? this.name,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      needsPinEnrollment: needsPinEnrollment ?? this.needsPinEnrollment,
      mustChangePin: mustChangePin ?? this.mustChangePin,
      branchIds: branchIds ?? this.branchIds,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
