part of '../archetype_composer.dart';

extension _ArchetypePayloadHelpers on ArchetypeComposer {
  /// Each node's OWN declared fields, keyed by `className` — the shape
  /// [PolymorphicClassEmitter] expects (it unions the ancestors itself).
  Map<String, List<PolymorphicField>> _ownFields(PolymorphicIr ir) => {
    for (final node in ir.nodes.values)
      nodeMapKey(node): <PolymorphicField>[
        for (final field in node.fields)
          PolymorphicField(
            name: field.name,
            type: field.type,
            isNullable: field.isNullable,
            suppressQuestionMark: field.suppressQuestionMark,
            isRedacted: field.isRedacted,
            constructorDefault: field.constructorDefault,
            staticMemberNames: field.staticMemberNames,
          ),
      ],
  };

  /// Each node's FULL payload (own + inherited, nearest-first, first
  /// declaration of a name winning), keyed by `className` — the shape
  /// [BoundaryCodecEmitter] expects: a leaf decodes every field its
  /// `fromTrusted` constructor takes, inherited ones included.
  ///
  /// An inherited field arrives spelled in the DECLARING node's scope: a union
  /// root's `T get payload` reaches `$Closed<U>` as type `T`, but `T` is not a
  /// type there — the generated class redeclares the field in its OWN scope
  /// (`final U payload`, see `PolymorphicClassEmitter._withInheritedFields`)
  /// and its `fromWire<U>`/`toWire` re-declare the type parameters `<U>`. So
  /// the type text is rebound POSITIONALLY into the receiving node's scope,
  /// exactly as the class emitter and the `extends` clause do
  /// (`Closed<U> extends Envelope<U>`); left alone it emits `_boundaryAs<T>`
  /// inside a method that declares `<U>` — `undefined_class` at analysis time,
  /// and an `invalid_override` on `toWire`'s encoder parameter.
  Map<String, List<BoundaryField>> _payloads(PolymorphicIr ir) {
    final result = <String, List<BoundaryField>>{};
    for (final node in ir.nodes.values) {
      final nodeParameters = PolymorphicClassEmitter.bareParameterNames(
        node.typeParameters,
      );
      final seen = <String>{};
      final payload = <BoundaryField>[];
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
        final ownerParameters = PolymorphicClassEmitter.bareParameterNames(
          owner.typeParameters,
        );
        for (final field in owner.fields) {
          if (node.isComputedMember(field.name)) continue;
          if (seen.add(field.name)) {
            payload.add(
              BoundaryField(
                name: field.name,
                type: PolymorphicClassEmitter.substituteTypeParameters(
                  field.emitsQuestionMark ? '${field.type}?' : field.type,
                  ownerParameters,
                  nodeParameters,
                ),
                isEnum: field.isEnum,
                enumElementTypes: field.enumElementTypes,
                enumWireTypes: field.enumWireTypes,
                wireElementTypes: field.wireElementTypes,
                wireInterfaceCodecs: field.wireInterfaceCodecs,
                wireName: field.wireName,
                ignore: field.isIgnored,
                includeIfNull: field.includeIfNull,
                unknownEnumValue: field.unknownEnumValue,
                defaultValue:
                    PolymorphicClassEmitter.portableConstructorDefault(
                      field.constructorDefault,
                      selfLowered: node.cleanName,
                      staticMemberNames: field.staticMemberNames,
                    ),
              ),
            );
          }
        }
      }
      result[nodeMapKey(node)] = payload;
    }
    return result;
  }
}
