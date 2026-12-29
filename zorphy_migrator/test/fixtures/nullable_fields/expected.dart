import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'input.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Profile {
  const $Profile({required this.id, this.email, this.age});

  final String id;

  final String? email;

  final int? age;
}
