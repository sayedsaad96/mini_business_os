/// Standard scale factors for inventory quantity precision.
///
/// Scale factor represents the divisor for raw values:
/// - Piece / Unit: scale 1 (integers only)
/// - Meter: scale 1000 (millimeter precision, 3 decimals)
/// - Kilogram: scale 1000 (gram precision, 3 decimals)
/// - Liter: scale 1000 (milliliter precision, 3 decimals)
class UnitScale {
  const UnitScale._();

  static const int piece = 1;
  static const int meter = 1000;
  static const int kilogram = 1000;
  static const int liter = 1000;
  static const int hundredth = 100;
}
