import 'package:equatable/equatable.dart';

class Category extends Equatable {
  final String id;
  final String merchantId;
  final String name;
  final String? description;

  const Category({
    required this.id,
    required this.merchantId,
    required this.name,
    this.description,
  });

  @override
  List<Object?> get props => [id, merchantId, name, description];
}
