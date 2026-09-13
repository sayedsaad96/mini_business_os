# Phase 11: Cloud Sync & Outbox Pattern Implementation Plan

Implement an offline-first, reliable cloud synchronization subsystem using the Outbox Pattern, connecting local Drift SQLite with the cloud (Supabase / Mock) without blocking POS operations.

## User Review Required

> [!IMPORTANT]
> **Database Schema Migration**: `AppDatabase.schemaVersion` will be upgraded from 1 to 2 to introduce the `sync_outbox` table. An `onUpgrade` step in the Drift migration strategy will ensure existing local SQLite databases upgrade without data loss.

## Proposed Changes

Grouped by component:

### Database & Schema (Core Layer)
- [NEW] `lib/core/database/tables/sync_outbox_table.dart`
- [MODIFY] `lib/core/database/app_database.dart` (add `SyncOutboxTable`, update `schemaVersion` to 2 with migration)
- Code Generation: run `dart run build_runner build --delete-conflicting-outputs`

### Domain Layer (Sync Models & Contracts)
- [NEW] `lib/features/sync/domain/models/sync_event.dart`
- [NEW] `lib/features/sync/domain/models/sync_result.dart`
- [NEW] `lib/features/sync/domain/services/cloud_sync_client.dart`
- [NEW] `lib/features/sync/domain/repositories/sync_repository.dart`

### Data Layer (Services & Repository Implementation)
- [NEW] `lib/features/sync/data/services/mock_cloud_sync_client.dart` (for 100% offline unit/widget testing)
- [NEW] `lib/features/sync/data/services/connectivity_service.dart` (streams online/offline status)
- [NEW] `lib/features/sync/data/repositories/sync_repository_impl.dart` (batching, exponential backoff, atomic queue dequeue)

### State Management & Dependency Injection
- [NEW] `lib/features/sync/presentation/cubit/sync_state.dart`
- [NEW] `lib/features/sync/presentation/cubit/sync_cubit.dart`
- [MODIFY] `lib/core/di/injection.dart` (register sync services, repository, and cubit)

### Presentation Layer & UI Integration
- [NEW] `lib/features/sync/presentation/widgets/sync_status_badge.dart` (live 4-state indicator)
- [NEW] `lib/features/sync/presentation/widgets/sync_status_sheet.dart` (diagnostic sheet with "مزامنة الآن" button)
- [MODIFY] `lib/app/app_router.dart` (embed `SyncStatusBadge` in `MerchantHomeScreen` AppBar)

---

## Verification Plan

### Automated Tests
- `test/core/database/sync_outbox_table_test.dart`
- `test/features/sync/sync_domain_test.dart`
- `test/features/sync/sync_repository_test.dart`
- `test/features/sync/sync_cubit_test.dart`
- `test/features/sync/sync_screen_test.dart`
- `flutter analyze`
- `flutter test` (100% pass across all 255+ tests)

### Manual Verification
- Verify that `SyncStatusBadge` displays "متصل ومزامن" when idle.
- Simulate an offline sale and verify that the badge transitions to "غير متصل (1 في الانتظار)".
- Tap the badge to open `SyncStatusSheet` and verify details.
- Tap "مزامنة الآن" and observe status transitioning to "متصل ومزامن".
