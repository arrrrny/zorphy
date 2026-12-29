import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'input.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Account {
  const $Account({required this.id, this.loginCount = 0});

  final String id;

  final int loginCount;
}
