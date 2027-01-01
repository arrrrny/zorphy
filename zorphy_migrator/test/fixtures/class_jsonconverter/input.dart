import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:json_annotation/json_annotation.dart';

part 'input.freezed.dart';

/// Class-level @JsonConverter on a freezed class -> manual item (never dropped).
@freezed
@JsonConverter()
class Money with _$Money {
  const factory Money(int cents) = _Money;
}
