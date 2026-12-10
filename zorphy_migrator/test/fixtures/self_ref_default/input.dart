import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

@freezed
class Repeat with _$Repeat {
  const factory Repeat({@Default(repeat) String repeat}) = _Repeat;
}
