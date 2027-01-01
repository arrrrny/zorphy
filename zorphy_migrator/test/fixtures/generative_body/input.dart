import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

/// v3 generative style: data declared as `final` body fields, no factory params.
@freezed
class Person with _$Person {
  const Person._();
  final String name;
  final int age;
}
