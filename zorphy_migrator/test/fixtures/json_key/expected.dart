import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:json_annotation/json_annotation.dart';

part 'input.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Event {
  const $Event({required this.id, required this.createdAt});

  final String id;

  @JsonKey(name: 'created_at')
  final DateTime createdAt;
}
