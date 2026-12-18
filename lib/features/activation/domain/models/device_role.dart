/// Server-assigned role of an activated device.
///
/// Owner devices pair the merchant owner's device to the business and are not
/// operational writers: they never post sales/purchases or push bundles. Writer
/// devices are the branch tills; each carries a server-assigned `writer_id` and
/// branch `writer_epoch` that must be present on every posted bundle.
enum DeviceRole {
  owner('owner'),
  writer('writer');

  const DeviceRole(this.wireValue);

  final String wireValue;

  /// Parses a wire value; absent values default to [writer] for tokens and
  /// registrations issued before role separation existed.
  static DeviceRole parse(Object? value, {DeviceRole fallback = writer}) {
    if (value == null) return fallback;
    if (value is! String) {
      throw const FormatException('device role is invalid');
    }
    switch (value.trim().toLowerCase()) {
      case 'owner':
        return owner;
      case 'writer':
        return writer;
      default:
        throw FormatException('device role "$value" is not supported');
    }
  }
}
