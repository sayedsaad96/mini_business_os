import '../models/merchant_settings.dart';

abstract class SettingsRepository {
  Future<MerchantSettingsModel> getSettings(
    String merchantId, {
    String? branchId,
  });

  Future<MerchantSettingsModel> saveSettings(
    MerchantSettingsModel settings, {
    String? branchId,
  });
}
