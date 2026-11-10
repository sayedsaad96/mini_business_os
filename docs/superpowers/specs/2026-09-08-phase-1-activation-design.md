# Mini Business OS — Phase 1: Merchant, Branch & Device Activation Spec

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](../../18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

## 1. Overview
Phase 1 implements the complete Merchant, Branch, and Operational Device Activation subsystem. It guarantees that an unactivated device cannot perform business transactions, validates one-time activation tokens, atomically persists the Merchant, Branch, and Device records in the local Drift SQLite database, configures the chosen Business Preset, logs the activation audit event, and transitions the user to the operational merchant shell in under 3 minutes.

## 2. Requirements Reference
- **00_README.md:** Approved Activation Security (one-time token, 10-minute expiry, rate limited, linked to merchant + branch + type, high entropy code).
- **01_PRODUCT_STRATEGY.md:** Admin Provisioning, Business Presets (garment supplies, supermarket, clothing, general trade), First sale under 3 minutes.
- **04_PRD.md:** FR-001 (Merchant Provisioning), FR-002 (Branch Provisioning), FR-003 (Device Activation), FR-032 (Activation Security).
- **05_SYSTEM_ARCHITECTURE.md:** Unactivated state -> Token redemption -> Merchant & Branch binding -> Device registration -> Token invalidation.
- **11_FLUTTER_IMPLEMENTATION_SOP.md:** Phase 1 implementation criteria.

## 3. Domain & Architecture Design

### 3.1 Business Presets (`lib/features/activation/domain/models/business_preset.dart`)
Enum or value object representing the beachhead and generic market presets:
- `garmentSupplies`:
  - Name Arabic: مستلزمات ملابس وخياطة
  - Default units: متر، طاقة/توب، بكرة، كرتونة، دستة
  - Stock mode: Fractional enabled, multi-unit enabled
  - Credit mode: Credit-heavy default
- `supermarket`:
  - Name Arabic: سوبرماركت وبقالة
  - Default units: قطعة، كرتونة، كجم
  - Sale mode: Barcode-first, cash default
- `clothing`:
  - Name Arabic: ملابس وأحذية
  - Default units: قطعة، علبة
  - Return rules: Enabled
- `generalTrade`:
  - Name Arabic: تجارة عامة
  - Default units: قطعة، كرتونة، متر، كجم
  - Flexible terms

### 3.2 Activation Payload & Validation (`lib/features/activation/domain/models/activation_payload.dart`)
- Validates code structure: e.g. prefix `ACT-`, payload decoding, or predefined demo/production tokens.
- Supported demo activation codes for offline initialization & testing:
  - `ACT-GARMENT-2026`: Binds to "محل البركة لمستلزمات الملابس", Branch "الفرع الرئيسي (الأزهر)", Preset `garmentSupplies`.
  - `ACT-SUPERMARKET-2026`: Binds to "سوبرماركت البركة", Branch "فرع المعادي", Preset `supermarket`.
  - `ACT-CLOTHING-2026`: Binds to "بوتيك الأناقة", Branch "فرع وسط البلد", Preset `clothing`.
  - `ACT-GENERAL-2026`: Binds to "الشركة العامة للتجارة", Branch "الفرع الرئيسي", Preset `generalTrade`.
- Production activation requires online atomic server redemption, expiry/rate-limit/replay checks and a device-bound idempotency key. Local decoding alone cannot establish one-time use. Demo tokens and helper chips are debug/test-only, isolated from production storage and cloud sync.

### 3.3 Repository (`lib/features/activation/domain/repositories/activation_repository.dart`)
```dart
abstract class ActivationRepository {
  Future<bool> isDeviceActivated();
  Future<Device?> getActiveDevice();
  Future<Merchant?> getActiveMerchant();
  Future<Branch?> getActiveBranch();
  Future<void> activateDevice({
    required String activationCode,
    required String deviceName,
    BusinessPreset? customPreset,
  });
}
```

### 3.4 Data Implementation (`lib/features/activation/data/repositories/activation_repository_impl.dart`)
- Checks `db.devices` and `db.merchants` for existing active records.
- In `activateDevice`:
  - Validates activation code.
  - Persists canonical merchant_id, branch_id and registered device_id returned by the server; never generates replacement merchant/branch identities locally.
  - Executes atomic transaction via `db.transaction(...)`:
    1. Insert `MerchantsCompanion`
    2. Insert `BranchesCompanion`
    3. Insert `DevicesCompanion`
    4. Enroll an operational Owner only from authenticated server-authorized enrollment, with local PIN setup; activation alone never grants Owner/Admin
    5. Insert `AuditLogsCompanion` (`action: device_activated`)
- Rollback cleanly on error.

### 3.5 State Management (`lib/features/activation/presentation/cubit/activation_cubit.dart`)
- States:
  - `ActivationInitial`
  - `ActivationLoading`
  - `ActivationSuccess(Merchant merchant, Branch branch, Device device)`
  - `ActivationFailure(String message)`
- Actions:
  - `checkActivationStatus()`
  - `submitActivation({required String code, required String deviceName, required BusinessPreset preset})`

### 3.6 Router Guard Integration (`lib/app/app_router.dart`)
- Update `GoRouter` redirect logic:
  - If `!isActivated` and route is `/home`, redirect to `/activation`.
  - If `isActivated` and route is `/activation`, redirect to `/home`.

### 3.7 UI Experience (`lib/features/activation/presentation/screens/activation_screen.dart`)
- Modern, clean Arabic RTL design.
- Quick preset selection cards with clear icons and description.
- Input fields for activation code and device name with clear hints.
- Quick-fill helper chips for demo/field tests (`مستلزمات خياطة`, `سوبرماركت`).
- Loading states, error alerts, and direct transition to `/home`.

## 4. Verification Plan
- Unit test `ActivationPayload` and token parsing.
- Integration test `ActivationRepositoryImpl` with in-memory SQLite DB verifying atomic write and audit logging.
- Bloc test `ActivationCubit` verifying state transitions.
- Widget test `ActivationScreen` verifying user interaction, preset selection, code submission, and redirection.
- Complete `flutter analyze` and `flutter test` clean pass.
