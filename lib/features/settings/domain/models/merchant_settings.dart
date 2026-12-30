import 'package:equatable/equatable.dart';

import '../../../../core/money/invoice_tax.dart';

class MerchantSettingsModel extends Equatable {
  const MerchantSettingsModel({
    required this.merchantId,
    required this.businessName,
    required this.currency,
    required this.businessPreset,
    this.branchId,
    this.branchName,
    this.logoPath,
    this.ownerName,
    this.phone,
    this.address,
    this.taxNumber,
    this.taxesEnabled = false,
    this.defaultTaxRateBasisPoints = 1400,
    this.pricesIncludeTax = false,
    this.defaultProductTaxable = true,
    this.allowNegativeStock = false,
    this.manufacturingEnabled = false,
    this.multiWarehouseEnabled = false,
    this.defaultCreditLimit,
    this.updatedAt,
  });

  final String merchantId;
  final String businessName;
  final String currency;
  final String businessPreset;
  final String? branchId;
  final String? branchName;
  final String? logoPath;
  final String? ownerName;
  final String? phone;
  final String? address;
  final String? taxNumber;
  final bool taxesEnabled;
  final int defaultTaxRateBasisPoints;
  final bool pricesIncludeTax;
  final bool defaultProductTaxable;
  final bool allowNegativeStock;
  final bool manufacturingEnabled;
  final bool multiWarehouseEnabled;
  final int? defaultCreditLimit;
  final DateTime? updatedAt;

  /// Returns the default [InvoiceTaxRule] applied to new sale/purchase drafts
  /// for a product with [isTaxable]. Returns `null` when taxes are globally
  /// disabled so untaxed drafts keep legacy behavior untouched.
  InvoiceTaxRule? defaultTaxRuleForProduct({required bool isTaxable}) {
    if (!taxesEnabled) return null;
    if (!isTaxable || defaultTaxRateBasisPoints <= 0) {
      return InvoiceTaxRule.exempt;
    }
    return InvoiceTaxRule(
      mode: pricesIncludeTax
          ? InvoiceTaxMode.inclusive
          : InvoiceTaxMode.exclusive,
      rateBasisPoints: defaultTaxRateBasisPoints,
    );
  }

  MerchantSettingsModel copyWith({
    String? merchantId,
    String? businessName,
    String? currency,
    String? businessPreset,
    String? branchId,
    String? branchName,
    String? logoPath,
    String? ownerName,
    String? phone,
    String? address,
    String? taxNumber,
    bool? taxesEnabled,
    int? defaultTaxRateBasisPoints,
    bool? pricesIncludeTax,
    bool? defaultProductTaxable,
    bool? allowNegativeStock,
    bool? manufacturingEnabled,
    bool? multiWarehouseEnabled,
    int? defaultCreditLimit,
    DateTime? updatedAt,
  }) => MerchantSettingsModel(
    merchantId: merchantId ?? this.merchantId,
    businessName: businessName ?? this.businessName,
    currency: currency ?? this.currency,
    businessPreset: businessPreset ?? this.businessPreset,
    branchId: branchId ?? this.branchId,
    branchName: branchName ?? this.branchName,
    logoPath: logoPath ?? this.logoPath,
    ownerName: ownerName ?? this.ownerName,
    phone: phone ?? this.phone,
    address: address ?? this.address,
    taxNumber: taxNumber ?? this.taxNumber,
    taxesEnabled: taxesEnabled ?? this.taxesEnabled,
    defaultTaxRateBasisPoints:
        defaultTaxRateBasisPoints ?? this.defaultTaxRateBasisPoints,
    pricesIncludeTax: pricesIncludeTax ?? this.pricesIncludeTax,
    defaultProductTaxable:
        defaultProductTaxable ?? this.defaultProductTaxable,
    allowNegativeStock: allowNegativeStock ?? this.allowNegativeStock,
    manufacturingEnabled: manufacturingEnabled ?? this.manufacturingEnabled,
    multiWarehouseEnabled: multiWarehouseEnabled ?? this.multiWarehouseEnabled,
    defaultCreditLimit: defaultCreditLimit ?? this.defaultCreditLimit,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    merchantId,
    businessName,
    currency,
    businessPreset,
    branchId,
    branchName,
    logoPath,
    ownerName,
    phone,
    address,
    taxNumber,
    taxesEnabled,
    defaultTaxRateBasisPoints,
    pricesIncludeTax,
    defaultProductTaxable,
    allowNegativeStock,
    manufacturingEnabled,
    multiWarehouseEnabled,
    defaultCreditLimit,
  ];
}
