import 'dart:math';

import 'package:equatable/equatable.dart';

/// Immutable representation of inventory and sales quantities using fixed-scale integers.
///
/// Prevents fractional precision loss and binary float drift when measuring items
/// by meter, kilogram, spool, roll, or piece.
class Quantity extends Equatable implements Comparable<Quantity> {
  final int rawValue;
  final int scale;

  const Quantity(this.rawValue, {this.scale = 1})
    : assert(scale > 0, 'Scale must be positive');

  /// Creates a Quantity from a double value by scaling and rounding deterministically.
  factory Quantity.fromDouble(double value, {int scale = 1000}) {
    assert(scale > 0, 'Scale must be positive');
    final raw = (value * scale).round();
    return Quantity(raw, scale: scale);
  }

  /// Creates an integer quantity with scale 1 (e.g. discrete pieces).
  factory Quantity.integer(int value) => Quantity(value, scale: 1);

  /// Zero quantity with specified scale.
  factory Quantity.zero({int scale = 1}) => Quantity(0, scale: scale);

  /// Double representation for display or legacy integrations.
  double toDouble() => rawValue / scale;

  bool get isZero => rawValue == 0;
  bool get isPositive => rawValue > 0;
  bool get isNegative => rawValue < 0;

  /// Checks if two quantities represent the same physical amount regardless of scale.
  /// E.g. Quantity(5, scale: 1).isEquivalentTo(Quantity(5000, scale: 1000)) == true.
  bool isEquivalentTo(Quantity other) {
    return rawValue * other.scale == other.rawValue * scale;
  }

  /// Converts this quantity to a target scale without rounding or truncation.
  Quantity rescaleExact(int targetScale, {int multiplier = 1}) {
    if (targetScale <= 0 || scale <= 0 || multiplier <= 0) {
      throw ArgumentError('Scales and multiplier must be positive');
    }
    final numerator = BigInt.from(rawValue) * BigInt.from(multiplier) * BigInt.from(targetScale);
    final denominator = BigInt.from(scale);
    if (numerator.remainder(denominator) != BigInt.zero) {
      throw ArgumentError('Quantity is not representable at the target scale');
    }
    final result = numerator ~/ denominator;
    final min = -(BigInt.one << 63);
    final max = (BigInt.one << 63) - BigInt.one;
    if (result < min || result > max) {
      throw RangeError('Rescaled quantity exceeds the signed integer range');
    }
    return Quantity(result.toInt(), scale: targetScale);
  }

  /// Converts this quantity to a target scale.
  Quantity convertToScale(int targetScale) {
    assert(targetScale > 0, 'Target scale must be positive');
    if (scale == targetScale) return this;

    if (targetScale > scale && targetScale % scale == 0) {
      final factor = targetScale ~/ scale;
      return Quantity(rawValue * factor, scale: targetScale);
    } else if (scale > targetScale && scale % targetScale == 0) {
      final factor = scale ~/ targetScale;
      return Quantity(rawValue ~/ factor, scale: targetScale);
    } else {
      final newRaw = ((rawValue * targetScale) / scale).round();
      return Quantity(newRaw, scale: targetScale);
    }
  }

  /// Returns a common scale suitable for exact arithmetic with [other].
  int _commonScale(Quantity other) {
    if (scale == other.scale) return scale;
    return max(scale, other.scale);
  }

  Quantity operator +(Quantity other) {
    final targetScale = _commonScale(other);
    final a = convertToScale(targetScale);
    final b = other.convertToScale(targetScale);
    return Quantity(a.rawValue + b.rawValue, scale: targetScale);
  }

  Quantity operator -(Quantity other) {
    final targetScale = _commonScale(other);
    final a = convertToScale(targetScale);
    final b = other.convertToScale(targetScale);
    return Quantity(a.rawValue - b.rawValue, scale: targetScale);
  }

  Quantity operator -() {
    return Quantity(-rawValue, scale: scale);
  }

  /// Multiplies the quantity by an integer factor.
  Quantity multiply(int factor) {
    return Quantity(rawValue * factor, scale: scale);
  }

  bool operator <(Quantity other) {
    return rawValue * other.scale < other.rawValue * scale;
  }

  bool operator <=(Quantity other) {
    return rawValue * other.scale <= other.rawValue * scale;
  }

  bool operator >(Quantity other) {
    return rawValue * other.scale > other.rawValue * scale;
  }

  bool operator >=(Quantity other) {
    return rawValue * other.scale >= other.rawValue * scale;
  }

  @override
  int compareTo(Quantity other) {
    final left = rawValue * other.scale;
    final right = other.rawValue * scale;
    return left.compareTo(right);
  }

  String _formatNumber() {
    if (scale == 1) return rawValue.toString();
    final d = toDouble();
    // Trim trailing zeros if clean integer or short decimal
    if (d == d.roundToDouble()) {
      return d.toInt().toString();
    }
    // Limit to max 4 decimal digits and remove trailing zeros
    String s = d.toStringAsFixed(3);
    while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// Formats quantity in English with optional unit name.
  String formatEnglish({String unitName = ''}) {
    final numStr = _formatNumber();
    return unitName.isNotEmpty ? '$numStr $unitName' : numStr;
  }

  /// Formats quantity in Arabic with optional unit name.
  String formatArabic({String unitName = ''}) {
    final numStr = _formatNumber();
    return unitName.isNotEmpty ? '$numStr $unitName' : numStr;
  }

  /// Formatted numeric representation without trailing zeros.
  String toDisplayString() => _formatNumber();

  @override
  String toString() => formatEnglish();

  @override
  List<Object?> get props => [rawValue, scale];
}
