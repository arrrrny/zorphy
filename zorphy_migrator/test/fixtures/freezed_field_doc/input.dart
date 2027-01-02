import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

@freezed
class Payload with _$Payload {
  const Payload._();
  /// The user identifier.
  final String id;
}
