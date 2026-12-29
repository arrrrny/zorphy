import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'input.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $User {
  const $User({required this.id, required this.name});

  final String id;

  final String name;
}
