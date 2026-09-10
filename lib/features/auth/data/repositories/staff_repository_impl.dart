import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/database/app_database.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/models/user_role.dart';
import '../../domain/repositories/staff_repository.dart';

class StaffRepositoryImpl implements StaffRepository {
  final AppDatabase _db;
  final Uuid _uuid;

  StaffRepositoryImpl({
    required AppDatabase db,
    Uuid? uuid,
  })  : _db = db,
        _uuid = uuid ?? const Uuid();

  static const String _salt = 'mini_pos_salt_2026';

  String _hashPin(String pin) {
    final bytes = utf8.encode('$pin:$_salt');
    return sha256.convert(bytes).toString();
  }

  @override
  Future<List<UserProfile>> getStaffMembers({
    required String merchantId,
    String? branchId,
    bool includeInactive = false,
  }) async {
    final query = _db.select(_db.users)
      ..where((u) {
        var predicate = u.merchantId.equals(merchantId);
        if (!includeInactive) {
          predicate = predicate & u.isActive.equals(true);
        }
        if (branchId != null && branchId.isNotEmpty) {
          predicate = predicate & (u.branchId.isNull() | u.branchId.equals(branchId));
        }
        return predicate;
      })
      ..orderBy([(u) => OrderingTerm(expression: u.name, mode: OrderingMode.asc)]);

    final rows = await query.get();
    return rows.map(_mapUserToProfile).toList();
  }

  @override
  Future<UserProfile?> getStaffById(String id) async {
    final row = await (_db.select(_db.users)..where((u) => u.id.equals(id))).getSingleOrNull();
    return row != null ? _mapUserToProfile(row) : null;
  }

  @override
  Future<UserProfile> createStaffMember({
    required String merchantId,
    String? branchId,
    required String name,
    required UserRole role,
    required String pin,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    final hashedPin = _hashPin(pin);

    await _db.into(_db.users).insert(
          UsersCompanion.insert(
            id: id,
            merchantId: merchantId,
            branchId: Value(branchId),
            name: name,
            role: role.name,
            pinHash: hashedPin,
            isActive: const Value(true),
            createdAt: Value(now),
          ),
        );

    return UserProfile(
      id: id,
      merchantId: merchantId,
      branchId: branchId,
      name: name,
      role: role,
      isActive: true,
      createdAt: now,
    );
  }

  @override
  Future<UserProfile> updateStaffMember({
    required String id,
    required String name,
    required UserRole role,
    String? branchId,
    bool? isActive,
  }) async {
    await (_db.update(_db.users)..where((u) => u.id.equals(id))).write(
      UsersCompanion(
        name: Value(name),
        role: Value(role.name),
        branchId: Value(branchId),
        isActive: isActive != null ? Value(isActive) : const Value.absent(),
      ),
    );

    final updated = await getStaffById(id);
    if (updated == null) {
      throw StateError('User with id $id not found after update');
    }
    return updated;
  }

  @override
  Future<void> setStaffPin({
    required String id,
    required String newPin,
  }) async {
    final hashed = _hashPin(newPin);
    await (_db.update(_db.users)..where((u) => u.id.equals(id))).write(
      UsersCompanion(
        pinHash: Value(hashed),
      ),
    );
  }

  @override
  Future<bool> verifyStaffPin({
    required String id,
    required String pin,
  }) async {
    final row = await (_db.select(_db.users)..where((u) => u.id.equals(id))).getSingleOrNull();
    if (row == null || !row.isActive) return false;
    final hashed = _hashPin(pin);
    return row.pinHash == hashed;
  }

  @override
  Future<UserProfile?> verifyAnyManagerOrOwnerPin({
    required String merchantId,
    required String pin,
    UserRole minimumRole = UserRole.manager,
  }) async {
    final hashed = _hashPin(pin);
    final users = await (_db.select(_db.users)
          ..where((u) => u.merchantId.equals(merchantId) & u.isActive.equals(true)))
        .get();

    for (final row in users) {
      if (row.pinHash == hashed) {
        final role = UserRole.fromString(row.role);
        if (role.hierarchyLevel >= minimumRole.hierarchyLevel) {
          return _mapUserToProfile(row);
        }
      }
    }
    return null;
  }

  UserProfile _mapUserToProfile(User row) {
    return UserProfile(
      id: row.id,
      merchantId: row.merchantId,
      branchId: row.branchId,
      name: row.name,
      role: UserRole.fromString(row.role),
      isActive: row.isActive,
      createdAt: row.createdAt,
    );
  }
}
