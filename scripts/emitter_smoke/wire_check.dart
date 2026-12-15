import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zorphy_emitter_smoke_probe/zuraffa_shapes.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

void _check(String name, bool condition) {
  if (!condition) throw StateError('wire contract failed: $name');
}

Map<String, Object?> _encodeInt(
  int value, {
  int depth = 0,
  int maxDepth = 64,
}) => {'value': value};

ZorphyBoundaryResult<int> _decodeInt(
  Map<String, Object?> raw, {
  ZorphyWireMode mode = ZorphyWireMode.tolerant,
  int depth = 0,
  int maxDepth = 64,
}) {
  final value = raw['value'];
  if (value is int) return BoundaryOk<int>(value);
  return const BoundaryErr<int>(
    targetType: 'int',
    violations: <FieldViolation>[],
  );
}

void main() {
  final checkpoint = Checkpoint.fromTrusted(
    id: 'c1',
    label: 'cp',
    recordedAt: DateTime.utc(2026, 12, 15),
  );
  final checkpointBack = Checkpoint.fromWire(checkpoint.toWire()).getOrThrow();
  _check('value round-trip', checkpointBack == checkpoint);

  final entry = OutboxEntry.fromTrusted(
    id: 'e1',
    attempts: 2,
    latencyMs: 1.5,
    delivered: false,
    createdAt: DateTime.utc(2026, 1, 2),
    tags: ['a', 'b'],
    counters: {'x': 1},
    flags: {'f'},
    mode: ZfaSyncMode.push,
    checkpoint: checkpoint,
    lastFailure: AppFailure.network(message: 'offline'),
  );
  final entryBack = OutboxEntry.fromWire(entry.toWire()).getOrThrow();
  _check(
    'entity round-trip (collections/enum/nested/failure)',
    entryBack == entry,
  );

  final strict = Checkpoint.fromWire({
    ...checkpoint.toWire(),
    'bogus': 1,
  }, mode: ZorphyWireMode.strict);
  _check('strict decode rejects an unknown field', !strict.isOk);

  final ready = CodecSliceReady<int>.fromTrusted(data: 7);
  final readyWire = ready.toWire(encodeT: _encodeInt);
  final readyBack = CodecSliceReady.fromWire<int>(
    readyWire,
    _decodeInt,
  ).getOrThrow();
  _check('generic union leaf round-trip', readyBack.data == 7);
  final rootBack = CodecSlice.fromWire<int>(readyWire, _decodeInt).getOrThrow();
  _check(
    'union root dispatches to its leaf',
    rootBack is CodecSliceReady<int> && rootBack.data == 7,
  );

  final route = RouteReady.fromTrusted(location: '/home', depth: 2);
  final routeBack = RouteState.fromWire(route.toWire()).getOrThrow();
  _check(
    'state root dispatches to its leaf',
    routeBack is RouteReady && routeBack.depth == 2,
  );

  final push = PushIntent(batchSize: 3, source: 'sync');
  final pushBack = SyncIntent.fromWire(push.toWire()).getOrThrow();
  _check(
    'intent root dispatches to its leaf',
    pushBack is PushIntent && pushBack.batchSize == 3,
  );

  print('wire contracts: OK');
}
