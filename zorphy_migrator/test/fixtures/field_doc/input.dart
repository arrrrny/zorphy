import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

/// v3 generative with documented body fields (field doc comments).
@freezed
class DocGen with _$DocGen {
  const DocGen._();

  ///The documented body name.
  final String name;

  ///The documented body age.
  final int age;
}
