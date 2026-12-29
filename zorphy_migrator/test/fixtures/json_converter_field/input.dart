import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:json_annotation/json_annotation.dart';

part 'input.freezed.dart';

@freezed
class Money with _$Money {
  const factory Money({
    @JsonConverter<String, int>('fromJson', 'toJson')
    int cents,
  }) = _Money;
}
