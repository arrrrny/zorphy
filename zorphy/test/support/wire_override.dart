import 'package:code_builder/code_builder.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

/// `toWire` overrides for every class in [root]'s hierarchy.
///
/// A generated archetype declares [ZorphyBoundedWireEncodable] (the marker
/// bases stay memberless, #1041), whose `toWire({int depth, int maxDepth})`
/// `PolymorphicClassEmitter` deliberately does not emit: the composer's codec
/// walk splices the real boundary codec in before the class is written.
/// A fixture that emits one hierarchy on its own — to compile it and exercise
/// equality, hashing or a collection snapshot — has to supply that member
/// itself, or the generated class is abstract-by-missing-member and the
/// program does not compile.
///
/// The body is empty on purpose: these fixtures assert behaviour that never
/// crosses the wire.
Map<String, List<Method>> wireOverridesFor(ZorphyNodeIr root) {
  final overrides = <String, List<Method>>{};

  void visit(ZorphyNodeIr node) {
    overrides[node.className] = [_emptyToWire()];
    for (final child in node.directSubTypes) {
      visit(child);
    }
  }

  visit(root);
  return overrides;
}

Method _emptyToWire() => Method((MethodBuilder m) {
  m
    ..name = 'toWire'
    ..returns = refer('Map<String, Object?>')
    // The exact interface signature: a bare `toWire()` would be an invalid
    // override of the bounded one.
    ..optionalParameters.addAll([
      Parameter((ParameterBuilder p) {
        p
          ..name = 'depth'
          ..named = true
          ..type = refer('int')
          ..defaultTo = const Code('0');
      }),
      Parameter((ParameterBuilder p) {
        p
          ..name = 'maxDepth'
          ..named = true
          ..type = refer('int')
          ..defaultTo = const Code('64');
      }),
    ])
    ..body = const Code('return <String, Object?>{};');
});
