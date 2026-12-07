/// Minimal pub.dev-discoverable example for the `zorphy` package.
///
/// Run with `dart run example/lib/main.dart` from the `zorphy` package root
/// (after `dart run build_runner build` if the generated part is not present).
library;

import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'main.zorphy.dart';

/// A single v3 `@ZorphyEntity` aggregate root.
// #region entity
@ZorphyEntity(principalKey: #id)
abstract class $Task {
  String get id;
  String get title;
  bool get done;
}
// #endregion entity

void main() {
  final task = Task.fromTrusted(
    id: '1',
    title: 'Ship zorphy 3.0.0',
    done: false,
  );
  final wire = task.toWire();
  final restored = Task.fromWire(wire).getOrThrow();
  print('task: ${restored.title} (done=${restored.done})');
}
