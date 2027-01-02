import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

@freezed
class Hybrid with _$Hybrid {
  const factory Hybrid({required String id}) = _Hybrid;
  final String extra;
}
