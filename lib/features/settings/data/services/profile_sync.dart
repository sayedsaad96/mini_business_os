import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';

typedef ProfileTransport = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> change,
);

/// A profile edit is neither a sale nor a staff policy. Keep the pending
/// proposals separate from the sequenced posting outbox and from credentials.
class ProfileSync {
  ProfileSync(this.db);
  final AppDatabase db;

  static String key(String merchant) => 'commercial.profile.$merchant';

  Stream<String?> watchState(String merchant) =>
      (db.select(db.syncMeta)..where((row) => row.key.equals(key(merchant))))
          .watchSingleOrNull()
          .map(
            (row) =>
                row == null ? null : jsonDecode(row.value)['state'] as String?,
          )
          .distinct();

  Future<Map<String, dynamic>> _read(String merchant) async {
    final row = await (db.select(
      db.syncMeta,
    )..where((r) => r.key.equals(key(merchant)))).getSingleOrNull();
    return row == null
        ? {'version': 0, 'queue': <dynamic>[]}
        : jsonDecode(row.value) as Map<String, dynamic>;
  }

  Future<void> _write(String merchant, Map<String, dynamic> data) async {
    await db
        .into(db.syncMeta)
        .insertOnConflictUpdate(
          SyncMetaCompanion.insert(
            key: key(merchant),
            value: jsonEncode(data),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  // Caller already owns the settings write transaction.
  Future<void> enqueue(
    String merchant,
    String? editor,
    Map<String, dynamic> fields,
  ) async {
    if (fields.isEmpty) return;
    final state = await _read(merchant);
    final queue = state['queue'] as List;
    queue.add({
      'id': const Uuid().v4(),
      'editor': editor,
      'version': state['version'],
      ...fields,
    });
    state['state'] = 'queued';
    await _write(merchant, state);
  }

  Future<void> refresh(String merchant, ProfileTransport post) async {
    final sent = await _read(merchant);
    final queue = sent['queue'] as List;
    final change = queue.isEmpty
        ? <String, dynamic>{}
        : queue.first as Map<String, dynamic>;
    final remote = await post(change);
    if (remote['merchant_id'] != merchant ||
        remote['version'] is! int ||
        remote['business_name'] is! String ||
        (remote['business_name'] as String).trim().isEmpty ||
        !const {
          'pending',
          'approved',
          'rejected',
          'conflict',
          'current',
        }.contains(remote['state'])) {
      throw const FormatException('Invalid profile response');
    }
    await db.transaction(() async {
      final state = await _read(merchant);
      final current = state['queue'] as List;
      if ((current.isEmpty ? null : current.first['id']) != change['id'] ||
          (remote['version'] as int) < (state['version'] as int)) {
        return;
      }
      final stage = remote['state'];
      if (stage == 'pending' || stage == 'conflict') {
        state['state'] = stage;
        await _write(merchant, state);
        return;
      }
      if (current.isNotEmpty) {
        if (stage != 'approved' && stage != 'rejected') return;
        current.removeAt(0);
      }
      final shop = await (db.select(
        db.merchants,
      )..where((r) => r.id.equals(merchant))).getSingle();
      final settings = await (db.select(
        db.merchantSettings,
      )..where((r) => r.merchantId.equals(merchant))).getSingleOrNull();
      // On migration preserve pre-existing local edits for explicit review.
      if (state['state'] == null &&
          stage == 'current' &&
          (shop.businessName != remote['business_name'] ||
              (settings?.phone != null &&
                  settings!.phone != remote['phone']))) {
        await enqueue(merchant, null, {
          if (shop.businessName != remote['business_name'])
            'business_name': shop.businessName,
          if (settings?.phone != null && settings!.phone != remote['phone'])
            'phone': settings.phone,
        });
        return;
      }
      state['version'] = remote['version'];
      state['state'] = current.isEmpty ? stage : 'queued';
      if (current.isEmpty) {
        if (shop.businessName != remote['business_name']) {
          await (db.update(
            db.merchants,
          )..where((r) => r.id.equals(merchant))).write(
            MerchantsCompanion(
              businessName: Value(remote['business_name'] as String),
            ),
          );
        }
        if (settings?.phone != remote['phone']) {
          await db
              .into(db.merchantSettings)
              .insertOnConflictUpdate(
                MerchantSettingsCompanion.insert(
                  merchantId: merchant,
                  phone: Value(remote['phone'] as String?),
                  updatedAt: Value(DateTime.now()),
                ),
              );
        }
      } else if (stage == 'approved' &&
          remote['version'] == change['version'] + 1) {
        // Only rebase a local successor on the immediately preceding approval.
        current.first['version'] = remote['version'];
      }
      await _write(merchant, state);
    });
  }
}
