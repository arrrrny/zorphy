import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:json_annotation/json_annotation.dart';

part 'input.zorphy.dart';

@ZorphyUnion()
abstract class $$Event {
  factory $$Event.named({
    required String label,
    int retryCount = 7,
    int priority = 3,
  }) = $NamedEvent;
}

@ZorphyValue()
class $NamedEvent implements $$Event {
  const $NamedEvent({
    required this.label,
    this.retryCount = 7,
    this.priority = 3,
  });

  @JsonKey(name: 'wire_label')
  final String label;

  final int retryCount;

  @JsonKey(name: 'priority_wire')
  final int priority;
}
