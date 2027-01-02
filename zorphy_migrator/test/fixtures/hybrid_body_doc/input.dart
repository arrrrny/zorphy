import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

@freezed
class Product with _$Product {
  const factory Product({
    required String id,
    required String name,
  }) = _Product;

  /// Internal stock count, not part of the factory.
  final int stock;

  /// Whether the product is archived.
  final bool archived;
}
