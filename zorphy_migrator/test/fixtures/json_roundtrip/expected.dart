import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'input.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Doc {
  const $Doc({required this.id, required this.title});

  final String id;

  final String title;
}
