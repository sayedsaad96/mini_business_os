import '../../../../core/quantity/quantity.dart';

class Roll {
  const Roll({
    this.id = '',
    required this.barcode,
    required this.color,
    required this.shade,
    required this.widthMm,
    required this.location,
    required this.remainingRaw,
    required this.source,
    this.originalRaw = 0,
    this.version = 0,
    this.remnant = false,
  });
  final String id, barcode, color, shade, location, source;
  final int widthMm, remainingRaw, originalRaw, version;
  final bool remnant;

  factory Roll.fromJson(Map<String, dynamic> json) => Roll(
    id: json['id'] as String,
    barcode: json['barcode'] as String,
    color: json['color'] as String,
    shade: json['shade'] as String,
    widthMm: json['width_mm'] as int,
    location: json['location'] as String,
    remainingRaw: json['remaining_raw'] as int,
    originalRaw: json['original_raw'] as int,
    version: json['version'] as int,
    source: json['source'] as String,
    remnant: json['remnant'] as bool,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'barcode': barcode.trim(),
    'color': color.trim(),
    'shade': shade.trim(),
    'width_mm': widthMm,
    'location': location.trim(),
    'remaining_raw': remainingRaw,
    'original_raw': originalRaw,
    'version': version,
    'source': source.trim(),
    'remnant': remnant,
  };
}

class RollPosition {
  const RollPosition({
    required this.productId,
    required this.name,
    required this.scale,
    required this.onHandRaw,
    required this.thresholdRaw,
    required this.revision,
    required this.rolls,
    required this.movementCount,
    required this.balanced,
  });
  final String productId, name;
  final int scale, onHandRaw, thresholdRaw, revision, movementCount;
  final List<Roll> rolls;
  final bool balanced;
  bool get enabled => revision > 0;

  RollSelection select(Roll roll, Quantity length) => RollSelection(
    rollId: roll.id,
    barcode: roll.barcode,
    version: roll.version,
    revision: revision,
    lengthRaw: length.rescaleExact(scale).rawValue,
    scale: scale,
  );
}

class RollSelection {
  const RollSelection({
    required this.rollId,
    required this.barcode,
    required this.version,
    required this.revision,
    required this.lengthRaw,
    required this.scale,
  });
  final String rollId, barcode;
  final int version, revision, lengthRaw, scale;
  Map<String, Object> toJson() => {
    'roll_id': rollId,
    'barcode': barcode,
    'version': version,
    'revision': revision,
    'length_raw': lengthRaw,
    'scale': scale,
  };
}

class CutConstraints {
  const CutConstraints({
    this.color,
    this.shade,
    this.widthMm,
    this.barcode,
    this.thresholdRaw = 0,
  });
  final String? color, shade, barcode;
  final int? widthMm;
  final int thresholdRaw;
  bool matches(Roll roll) {
    bool match(String? desired, String value) =>
        desired == null ||
        desired.trim().isEmpty ||
        desired.trim().toLowerCase() == value.toLowerCase();
    return match(color, roll.color) &&
        match(shade, roll.shade) &&
        match(barcode, roll.barcode) &&
        (widthMm == null || widthMm == roll.widthMm);
  }
}

class CutProposal {
  const CutProposal(
    this.roll,
    this.longestRaw,
    this.remainderRaw,
    this.wasteRaw,
  );
  final Roll? roll;
  final int longestRaw, remainderRaw, wasteRaw;
  bool get canCut => roll != null;
  int get sellableRaw => remainderRaw - wasteRaw;
}

/// Roll lengths and threshold are in the product's base scale, like [length].
CutProposal proposeCut(
  Quantity length,
  List<Roll> rolls,
  CutConstraints constraints,
) {
  if (!length.isPositive || constraints.thresholdRaw < 0) {
    throw ArgumentError('Invalid cut');
  }
  Roll? best;
  var longest = 0;
  for (final roll in rolls) {
    final raw = roll.remainingRaw;
    if (raw < constraints.thresholdRaw || !constraints.matches(roll)) {
      continue;
    }
    if (raw > longest) {
      longest = raw;
    }
    if (raw >= length.rawValue &&
        (best == null ||
            raw < best.remainingRaw ||
            (raw == best.remainingRaw &&
                roll.barcode.compareTo(best.barcode) < 0))) {
      best = roll;
    }
  }
  final rest = best == null ? 0 : best.remainingRaw - length.rawValue;
  return CutProposal(
    best,
    longest,
    rest,
    rest < constraints.thresholdRaw ? rest : 0,
  );
}
