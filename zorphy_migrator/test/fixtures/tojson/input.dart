import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

@Freezed(toJson: true)
class Payload with _$Payload {
  const factory Payload({required String body}) = _Payload;
}
