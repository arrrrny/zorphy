import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'input.zorphy.dart';

@ZorphyValue()
abstract class $Box<T> {
  const $Box({required this.value, this.history});

  final T value;

  final List<T>? history;
}
