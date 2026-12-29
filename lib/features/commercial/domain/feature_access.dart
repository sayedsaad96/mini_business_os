import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../../core/config/activation_mode.dart';
import '../../../core/config/server_config.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/tables/commercial_records_table.dart';
import '../../../core/di/injection.dart';
import '../../activation/data/services/commercial_client.dart';
import '../../activation/domain/repositories/activation_repository.dart';
import '../../auth/domain/models/app_capability.dart';
import '../../auth/domain/services/staff_access_authorizer.dart';
import '../../auth/domain/services/staff_auth_service.dart';
import '../../sync/domain/services/operator_control_service.dart';

enum ValueFeature {
  lostSales('lost_sales'),
  replacementCost('replacement_cost'),
  purchasePlanner('purchase_planner'),
  opportunities('opportunities'),
  ownerDigest('owner_digest'),
  slowStock('slow_stock'),
  collections('collections'),
  reviewAlerts('review_alerts'),
  verticalTools('vertical_tools');

  const ValueFeature(this.key);
  final String key;
}

bool canUse(
  ValueFeature feature,
  AppCapability capability,
  Set<String> grants, {
  required bool staffAllowed,
  required bool enabled,
}) =>
    enabled &&
    staffAllowed &&
    grants.contains(feature.key) &&
    switch (feature) {
      ValueFeature.verticalTools => const {
        AppCapability.manageInventory,
        AppCapability.createSale,
        AppCapability.createReturn,
      }.contains(capability),
      ValueFeature.collections => const {
        AppCapability.viewParties,
        AppCapability.manageParties,
        AppCapability.recordReceipt,
        AppCapability.viewReports,
        AppCapability.viewOwnerControl,
        AppCapability.exportReports,
      }.contains(capability),
      ValueFeature.reviewAlerts => const {
        AppCapability.viewAuditLogs,
        AppCapability.viewOwnerControl,
        AppCapability.viewReports,
        AppCapability.viewProfitReports,
        AppCapability.managePolicies,
      }.contains(capability),
      ValueFeature.lostSales => const {
        AppCapability.viewReports,
        AppCapability.createSale,
        AppCapability.createPurchase,
        AppCapability.manageProducts,
      }.contains(capability),
      ValueFeature.replacementCost => const {
        AppCapability.manageProducts,
        AppCapability.createSale,
        AppCapability.viewProfitReports,
        AppCapability.createPurchase,
      }.contains(capability),
      ValueFeature.purchasePlanner => const {
        AppCapability.createPurchase,
        AppCapability.viewReports,
        AppCapability.viewProfitReports,
      }.contains(capability),
      ValueFeature.opportunities => const {
        AppCapability.viewOwnerControl,
        AppCapability.viewReports,
        AppCapability.viewProfitReports,
      }.contains(capability),
      ValueFeature.ownerDigest => const {
        AppCapability.viewOwnerControl,
        AppCapability.viewReports,
        AppCapability.viewProfitReports,
        AppCapability.exportReports,
      }.contains(capability),
      ValueFeature.slowStock => const {
        AppCapability.viewInventory,
        AppCapability.manageInventory,
        AppCapability.viewProfitReports,
        AppCapability.viewReports,
      }.contains(capability),
    };

/// Binds a service instance to one live staff session, even after a PIN switch.
class CommercialScope {
  CommercialScope._(
    this.db,
    this.merchantId,
    this.branchId,
    this.userId,
    this._sessionId,
  );
  @visibleForTesting
  factory CommercialScope.forTesting(
    AppDatabase db,
    String merchantId,
    String branchId,
    String userId,
  ) {
    if (!kDebugMode) {
      throw StateError('Test scope disabled');
    }
    return CommercialScope._(db, merchantId, branchId, userId, null);
  }

  final AppDatabase db;
  final String merchantId, branchId, userId;
  final String? _sessionId;
  String? get sessionId => _sessionId;
  bool get isPairedOwner =>
      _sessionId != null &&
      !pilot &&
      getIt.isRegistered<CommercialClient>() &&
      getIt<CommercialClient>().licence?.isWriter == false;

  Future<bool> allows(ValueFeature feature, AppCapability capability) async {
    try {
      await require(feature, capability);
      return true;
    } on StateError {
      return false;
    } on FormatException {
      return false;
    }
  }

  // A server-backed register must use signed grants even in a debug build.
  static bool get pilot =>
      buildActivationMode.allowsDemo &&
      !isServerConfigured &&
      !getIt.isRegistered<CommercialClient>() &&
      const bool.fromEnvironment('MBOS_VALUE_PILOT', defaultValue: true);

  static bool get configured => pilot || getIt.isRegistered<CommercialClient>();

  static Future<CommercialScope?> current(
    ValueFeature feature,
    AppCapability capability,
  ) async {
    if (!configured || !getIt.isRegistered<StaffAuthService>()) {
      return null;
    }
    final session = getIt<StaffAuthService>().activeSession;
    if (session == null) {
      return null;
    }
    final scope = CommercialScope._(
      getIt<AppDatabase>(),
      session.merchantId,
      session.branchId,
      session.userId,
      session.id,
    );
    try {
      await scope.require(feature, capability);
      return scope;
    } on StateError {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> require(ValueFeature feature, AppCapability capability) async {
    if (_sessionId == null && kDebugMode) {
      return;
    }
    final auth = getIt<StaffAuthService>();
    final authorizer = getIt<StaffAccessAuthorizer>();
    if (!configured || auth.activeSession?.id != _sessionId || auth.isLocked) {
      throw StateError('Inactive session');
    }
    final grants = <String>{};
    if (pilot) {
      grants.addAll(ValueFeature.values.map((f) => f.key));
    } else {
      final licence = getIt<CommercialClient>().licence;
      if (licence == null ||
          licence.merchantId != merchantId ||
          licence.branchId != branchId ||
          licence.deviceId != auth.activeSession?.deviceId ||
          (licence.isWriter
              ? !licence.isUsableAt(DateTime.now())
              : feature != ValueFeature.ownerDigest ||
                    licence.subscriptionStatus != 'active' ||
                    !DateTime.now().isBefore(licence.offlineGraceUntil) ||
                    DateTime.now().isBefore(
                      licence.issuedAt.subtract(const Duration(minutes: 5)),
                    )) ||
          !licence.valueFeatures.contains(feature.key) ||
          !await getIt<ActivationRepository>().isSessionAuthorized()) {
        throw StateError('Feature not licensed');
      }
      grants.addAll(licence.valueFeatures);
    }
    final enabled =
        pilot ||
        !getIt.isRegistered<OperatorControlService>() ||
        await getIt<OperatorControlService>().isEnabled(
          feature.key,
          defaultValue: true,
        );
    if (!canUse(
      feature,
      capability,
      grants,
      staffAllowed: authorizer.canAccess(capability, branchId: branchId),
      enabled: enabled,
    )) {
      throw StateError('Access denied');
    }
    final session = await authorizer.requireCapability(
      capability,
      merchantId: merchantId,
      branchId: branchId,
    );
    if (session.id != _sessionId ||
        session.userId != userId ||
        auth.activeSession?.id != _sessionId ||
        auth.isLocked) {
      throw StateError('Staff changed');
    }
  }

  void _check(String kind) {
    if (!commercialRecordKinds.contains(kind)) {
      throw ArgumentError.value(kind);
    }
    if (_sessionId != null) {
      final auth = getIt<StaffAuthService>();
      if (auth.isLocked || auth.activeSession?.id != _sessionId) {
        throw StateError('Staff changed');
      }
    }
  }

  Future<List<Map<String, dynamic>>> rows(String table) async {
    _check(table);
    final records =
        await (db.select(db.commercialRecords)
              ..where(
                (r) =>
                    r.merchantId.equals(merchantId) &
                    r.branchId.equals(branchId) &
                    r.kind.equals(table),
              )
              ..orderBy([
                (r) => OrderingTerm.asc(r.updatedAt),
                (r) => OrderingTerm.asc(r.id),
              ]))
            .get();
    return records
        .map((r) => jsonDecode(r.payload) as Map<String, dynamic>)
        .toList();
  }

  Future<CommercialRecord?> _find(String table, String id) {
    _check(table);
    return (db.select(db.commercialRecords)..where(
          (r) =>
              r.merchantId.equals(merchantId) &
              r.branchId.equals(branchId) &
              r.kind.equals(table) &
              r.id.equals(id),
        ))
        .getSingleOrNull();
  }

  Future<Map<String, dynamic>?> read(String table, String id) async {
    final record = await _find(table, id);
    return record == null
        ? null
        : jsonDecode(record.payload) as Map<String, dynamic>;
  }

  Future<void> put(String table, String id, Map<String, dynamic> record) =>
      db.transaction(() async {
        if (id.trim().isEmpty) {
          throw ArgumentError('Missing record identifier');
        }
        final existing = await _find(table, id);
        final payload = jsonEncode({...record, 'id': id});
        if (existing?.payload == payload) {
          return;
        }
        _check(table);
        await db
            .into(db.commercialRecords)
            .insertOnConflictUpdate(
              CommercialRecord(
                id: id,
                merchantId: merchantId,
                branchId: branchId,
                kind: table,
                payload: payload,
                actorId: userId,
                updatedAt: DateTime.now().toUtc(),
                revision: (existing?.revision ?? 0) + 1,
              ),
            );
      });
}
