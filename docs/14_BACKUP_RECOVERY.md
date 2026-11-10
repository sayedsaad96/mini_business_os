# Mini Business OS — Backup & Recovery

> **v4.3 normative baseline:** [18_BUSINESS_INTEGRITY_CONTRACT.md](18_BUSINESS_INTEGRITY_CONTRACT.md) governs integrity rules, entity ownership and phase numbering. This document is a design requirement, not proof of implemented behavior.

# 1. Principle

Sync is not backup.

Sync replicates current data.
Backup provides a recovery point.

---

# 2. Local Backup

MVP backup package includes:
- local database snapshot/export
- merchant_id
- branch metadata
- schema_version
- app_version
- created_at
- checksum/integrity metadata

---

# 3. Backup Trigger

User can manually create backup.

Later:
- scheduled local backup
- encrypted cloud backup

---

# 4. Restore Validation

Before restore validate:
- backup readable
- supported schema version
- merchant identity
- integrity/checksum
- backup date
- required migrations

---

# 5. Safe Restore Flow

1. User selects backup.
2. App shows:
   - business name
   - date
   - version
3. User confirms.
4. App creates safety backup of current state.
5. Restore runs.
6. Data integrity checks run.
7. App reports success/failure.

---

# 6. Failure Behavior

If restore fails:
- do not leave partial state
- revert using safety backup where possible
- preserve diagnostic log

---

# 7. Cloud Backup

Future/Pro:
- encrypted
- merchant-scoped
- retention policy
- restore history

Cloud Backup remains separate from transactional sync.

---
# 8. Backup Storage Destination

MVP does not force a proprietary cloud destination.

## Windows
Use native Save As / folder picker.

Recommended default:
- suggest a dated filename
- allow external drive or network folder if chosen by the user

## Android
Use system document picker and/or share sheet.

## iOS
Use Files and/or share sheet.

The user may save to a cloud provider exposed through the OS file system, but the app does not require direct Google Drive/Dropbox APIs in MVP.

## File Naming

Recommended:
`mini-business-os_<merchant-code>_<yyyy-mm-dd_hhmm>.mbbackup`

---

# V4.3 Recovery Requirements

The full restore procedure is contract §11. Include consistent outbox/event IDs/sequences/epoch/watermark and encrypt export with authenticated encryption and a recovery passphrase. Exclude reusable cloud/device secrets and unprotected credentials. Validate branch as well as merchant. Restore into staging after safety snapshot, verify then swap atomically. A cloud-linked restored database cannot resume writes offline: reconcile newer cloud history and pending outbox by stable IDs, rebuild balances/counters and refresh authorization first. New-device restore follows writer replacement. Never replay old events under new IDs or roll newer cloud balances back to the backup date.
