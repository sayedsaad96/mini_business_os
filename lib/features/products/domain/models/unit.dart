import 'package:equatable/equatable.dart';

class Unit extends Equatable {
  final String id;
  final String merchantId;
  final String? branchId;
  final String name;
  final String symbol;
  final int scale;

  const Unit({
    required this.id,
    required this.merchantId,
    this.branchId,
    required this.name,
    required this.symbol,
    this.scale = 1,
  });

  bool get isDiscrete => scale == 1;
  bool get isFractional => scale > 1;

  @override
  List<Object?> get props => [id, merchantId, branchId, name, symbol, scale];
}
