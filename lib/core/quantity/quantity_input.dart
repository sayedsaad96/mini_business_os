import 'quantity.dart';

/// Parses a decimal quantity without using floating point or rounding.
Quantity parseQuantityInput(String input, {required int scale}) {
  if (scale <= 0) throw ArgumentError.value(scale, 'scale');
  final normalized = input.trim().replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
    final code = match[0]!.codeUnitAt(0);
    return String.fromCharCode(48 + code - (code >= 0x06f0 ? 0x06f0 : 0x0660));
  }).replaceAll('٫', '.');
  final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d+))?$').firstMatch(normalized);
  if (match == null) throw ArgumentError('Invalid quantity');
  final fraction = match.group(3) ?? '';
  final denominator = BigInt.from(10).pow(fraction.length);
  final numerator = BigInt.parse('${match.group(2)}$fraction') * BigInt.from(scale);
  if (numerator.remainder(denominator) != BigInt.zero) {
    throw ArgumentError('Quantity is not representable at the unit scale');
  }
  var raw = numerator ~/ denominator;
  if (match.group(1) == '-') raw = -raw;
  if (raw < -(BigInt.one << 63) || raw > (BigInt.one << 63) - BigInt.one) {
    throw RangeError('Quantity exceeds the signed integer range');
  }
  return Quantity(raw.toInt(), scale: scale);
}
