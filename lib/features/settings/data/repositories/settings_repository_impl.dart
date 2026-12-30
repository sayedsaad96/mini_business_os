import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../domain/models/merchant_settings.dart';
import '../../domain/repositories/settings_repository.dart';
import '../services/profile_sync.dart';

class SettingsRepositoryImpl implements SettingsRepository {
  SettingsRepositoryImpl(this._db, {this._authorizer});

  final AppDatabase _db;
  final StaffAccessAuthorizer? _authorizer;
  static const _uuid = Uuid();

  @override
  Future<MerchantSettingsModel> getSettings(
    String merchantId, {
    String? branchId,
  }) async {
    final merchant = await (_db.select(_db.merchants)
          ..where((m) => m.id.equals(merchantId)))
        .getSingle();
    Branch? branch;
    if (branchId != null) {
      branch = await (_db.select(_db.branches)
            ..where(
              (b) => b.id.equals(branchId) & b.merchantId.equals(merchantId),
            ))
          .getSingleOrNull();
    } else {
      branch = await (_db.select(_db.branches)
            ..where(
              (b) =>
                  b.merchantId.equals(merchantId) & b.status.equals('active'),
            )
            ..limit(1))
          .getSingleOrNull();
    }
    final row = await (_db.select(_db.merchantSettings)
          ..where((s) => s.merchantId.equals(merchantId)))
        .getSingleOrNull();

    final isFactoryPreset =
        merchant.businessPreset == BusinessPreset.factoryOperations.code;
    return MerchantSettingsModel(
      merchantId: merchant.id,
      businessName: merchant.businessName,
      currency: merchant.currency,
      businessPreset: merchant.businessPreset,
      branchId: branch?.id,
      branchName: branch?.name,
      logoPath: row?.logoPath,
      ownerName: row?.ownerName,
      phone: row?.phone,
      address: row?.address,
      taxNumber: row?.taxNumber,
      taxesEnabled: row?.taxesEnabled ?? false,
      defaultTaxRateBasisPoints: row?.defaultTaxRateBasisPoints ?? 1400,
      pricesIncludeTax: row?.pricesIncludeTax ?? false,
      defaultProductTaxable: row?.defaultProductTaxable ?? true,
      allowNegativeStock: row?.allowNegativeStock ?? false,
      manufacturingEnabled: isFactoryPreset || (row?.manufacturingEnabled ?? false),
      multiWarehouseEnabled: row?.multiWarehouseEnabled ?? isFactoryPreset,
      defaultCreditLimit: row?.defaultCreditLimit,
      updatedAt: row?.updatedAt,
    );
  }

  @override
  Future<MerchantSettingsModel> saveSettings(
    MerchantSettingsModel settings, {
    String? branchId,
  }) async {
    final session = await _authorizer?.requireCapability(
      AppCapability.manageSettings,
      merchantId: settings.merchantId,
      branchId: branchId ?? settings.branchId,
    );
    final businessName = settings.businessName.trim();
    if (businessName.isEmpty) {
      throw ArgumentError(
        l10n('اسم النشاط مطلوب', 'Business name is required'),
      );
    }
    if (settings.defaultTaxRateBasisPoints < 0 ||
        settings.defaultTaxRateBasisPoints > 10000) {
      throw ArgumentError(
        l10n(
          'نسبة الضريبة يجب أن تكون بين 0% و 100%',
          'Tax rate must be between 0% and 100%',
        ),
      );
    }
    final nextCurrency = settings.currency.trim().toUpperCase();
    if (nextCurrency.isEmpty) {
      throw ArgumentError(
        l10n('رمز العملة مطلوب', 'Currency code is required'),
      );
    }

    return _db.transaction(() async {
      final merchant = await (_db.select(_db.merchants)
            ..where((m) => m.id.equals(settings.merchantId)))
          .getSingle();

      final manufacturingEnabled =
          settings.businessPreset == BusinessPreset.factoryOperations.code ||
          settings.manufacturingEnabled;
      if (nextCurrency != merchant.currency.toUpperCase()) {
        final hasPosted = await _hasPostedTransactions(settings.merchantId);
        if (hasPosted) {
          throw StateError(
            l10n(
              'لا يمكن تغيير العملة بعد تسجيل معاملات مرحّلة',
              'Currency cannot be changed after posted transactions exist',
            ),
          );
        }
      }

      final oldSettings = await (_db.select(_db.merchantSettings)
            ..where((r) => r.merchantId.equals(settings.merchantId))).getSingleOrNull();
      final phone = _cleanOptional(settings.phone);
      await ProfileSync(_db).enqueue(merchant.id,session?.userId,{
        if (merchant.businessName != businessName) 'business_name':businessName,
        if (oldSettings?.phone != phone) 'phone':phone,
      });
      await (_db.update(_db.merchants)
            ..where((m) => m.id.equals(settings.merchantId)))
          .write(
            MerchantsCompanion(
              businessName: Value(businessName),
              currency: Value(nextCurrency),
              businessPreset: Value(settings.businessPreset),
            ),
          );

      final targetBranchId = branchId ?? settings.branchId;
      final branchName = settings.branchName?.trim();
      if (targetBranchId != null &&
          branchName != null &&
          branchName.isNotEmpty) {
        await (_db.update(_db.branches)
              ..where(
                (b) =>
                    b.id.equals(targetBranchId) &
                    b.merchantId.equals(settings.merchantId),
              ))
            .write(BranchesCompanion(name: Value(branchName)));
      }

      final now = DateTime.now();
      await _db.into(_db.merchantSettings).insertOnConflictUpdate(
            MerchantSettingsCompanion.insert(
              merchantId: settings.merchantId,
              logoPath: Value(_cleanOptional(settings.logoPath)),
              ownerName: Value(_cleanOptional(settings.ownerName)),
              phone: Value(_cleanOptional(settings.phone)),
              address: Value(_cleanOptional(settings.address)),
              taxNumber: Value(_cleanOptional(settings.taxNumber)),
              taxesEnabled: Value(settings.taxesEnabled),
              defaultTaxRateBasisPoints:
                  Value(settings.defaultTaxRateBasisPoints),
              pricesIncludeTax: Value(settings.pricesIncludeTax),
              defaultProductTaxable: Value(settings.defaultProductTaxable),
              allowNegativeStock: Value(settings.allowNegativeStock),
              manufacturingEnabled: Value(manufacturingEnabled),
              multiWarehouseEnabled: Value(settings.multiWarehouseEnabled),
              defaultCreditLimit: Value(settings.defaultCreditLimit),
              updatedAt: Value(now),
            ),
          );

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: settings.merchantId,
              branchId: Value(targetBranchId),
              userId: Value(session?.userId),
              action: 'settings.updated',
              entityType: 'merchant_settings',
              entityId: settings.merchantId,
              detailsJson: Value(
                jsonEncode({
                  'businessName': businessName,
                  'currency': nextCurrency,
                  'taxesEnabled': settings.taxesEnabled,
                  'defaultTaxRateBasisPoints':
                      settings.defaultTaxRateBasisPoints,
                  'pricesIncludeTax': settings.pricesIncludeTax,
                  'defaultProductTaxable': settings.defaultProductTaxable,
                  'manufacturingEnabled': manufacturingEnabled,
                  'multiWarehouseEnabled': settings.multiWarehouseEnabled,
                }),
              ),
              createdAt: Value(now),
            ),
          );

      return getSettings(settings.merchantId, branchId: targetBranchId);
    });
  }

  Future<bool> _hasPostedTransactions(String merchantId) async {
    for (final table in [
      'sales',
      'purchases',
      'returns',
      'expenses',
      'party_transactions',
      'stock_movements',
    ]) {
      final row = await _db
          .customSelect(
            'SELECT 1 FROM $table WHERE merchant_id = ? LIMIT 1',
            variables: [Variable.withString(merchantId)],
          )
          .getSingleOrNull();
      if (row != null) return true;
    }
    return false;
  }

  String? _cleanOptional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
