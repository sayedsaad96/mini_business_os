import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

class BusinessTimeZone {
  // The app provisions Egyptian branches by default. Existing branches can
  // confirm or change this when they operate in a different location.
  static const defaultId = 'Africa/Cairo';
  static final _locations = _initialize();
  static final List<String> ids = List.unmodifiable(
    _locations.keys.toList()..sort(),
  );

  static bool isKnown(String id) => _locations.containsKey(id);

  static Map<String, tz.Location> _initialize() {
    data.initializeTimeZones();
    return tz.timeZoneDatabase.locations;
  }

  static tz.Location _location(String id) =>
      _locations[id] ??
      (throw ArgumentError.value(
        id,
        'timeZoneId',
        'Unknown business timezone',
      ));

  /// Returns the civil date in this zone as a date-only UTC value.
  static DateTime dateAt(DateTime instant, String id) {
    final local = localTime(instant, id);
    return DateTime.utc(local.year, local.month, local.day);
  }

  static DateTime localTime(DateTime instant, String id) =>
      tz.TZDateTime.from(instant, _location(id));

  static DateTime startOfDay(DateTime civilDate, String id) => tz.TZDateTime(
    _location(id),
    civilDate.year,
    civilDate.month,
    civilDate.day,
  ).toUtc();
}
