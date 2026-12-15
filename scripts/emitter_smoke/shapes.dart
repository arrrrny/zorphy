import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

part 'zuraffa_shapes.zorphy.dart';

// Representative archetype shapes taken from how zuraffa_core declares its own
// generated types: Value objects carrying primitives, enums, DateTime,
// collections and nested values; a generic Union over a payload type; a State
// hierarchy; Intent commands; and an Entity aggregate root.

enum ZfaSyncMode { push, pull }

@ZorphyValue()
abstract class $Checkpoint {
  String get id;
  String get label;
  DateTime get recordedAt;
}

@ZorphyEntity(principalKey: #id)
abstract class $OutboxEntry {
  String get id;
  int get attempts;
  double? get latencyMs;
  bool get delivered;
  DateTime get createdAt;
  List<String> get tags;
  Map<String, int> get counters;
  Set<String> get flags;
  ZfaSyncMode get mode;
  $Checkpoint? get checkpoint;
  AppFailure? get lastFailure;
}

@ZorphyUnion()
abstract class $CodecSlice<T> {
  factory $CodecSlice.idle() = $CodecSliceIdle<T>;
  factory $CodecSlice.ready(T data) = $CodecSliceReady<T>;
  factory $CodecSlice.failed(AppFailure failure) = $CodecSliceFailed<T>;
}

@ZorphyValue()
class $CodecSliceIdle<T> implements $CodecSlice<T> {
  const $CodecSliceIdle();
}

@ZorphyValue()
class $CodecSliceReady<T> implements $CodecSlice<T> {
  final T data;

  const $CodecSliceReady(this.data);
}

@ZorphyValue()
class $CodecSliceFailed<T> implements $CodecSlice<T> {
  final AppFailure failure;

  const $CodecSliceFailed(this.failure);
}

@ZorphyState()
abstract class $RouteState {
  String get location;
}

@ZorphyState()
abstract class $RouteReady implements $RouteState {
  int get depth;
}

@ZorphyIntent(replaySafe: true)
abstract class $SyncIntent {
  String get source;
}

@ZorphyIntent(replaySafe: false)
abstract class $PushIntent implements $SyncIntent {
  int get batchSize;
}
