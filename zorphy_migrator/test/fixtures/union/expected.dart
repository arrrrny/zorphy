import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

@ZorphyUnion()
abstract class $$Result {
  factory $$Result.ok(String value) = $Ok;

  factory $$Result.err(String message, int? code) = $Err;
}

@ZorphyValue()
class $Ok implements $$Result {
  const $Ok(this.value);

  final String value;
}

@ZorphyValue()
class $Err implements $$Result {
  const $Err(this.message, this.code);

  final String message;

  final int? code;
}
