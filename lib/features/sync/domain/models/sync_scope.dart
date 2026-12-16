/// Independent server read streams for one branch.
///
/// `control` carries owner decisions and access changes; those must be
/// applied before the outbox is pushed. `posting` carries the durable posting
/// history used for recovery, so its cursor advances without replaying the
/// branch's own committed sales.
enum SyncScope {
  control('control'),
  posting('posting');

  const SyncScope(this.wireValue);

  final String wireValue;

  static SyncScope fromWire(String? value) =>
      value == posting.wireValue ? posting : control;
}
