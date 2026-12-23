/// The indexes class spec.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension _EntityDescriptorIndexes on EntityDescriptorGenerator {
  Class _buildIndexesClass(ZorphyNodeIr node) {
    final name = node.cleanName;
    final byName = {
      for (final field in _visibleFields(node)) field.name: field,
    };
    final computedByName = <String, _DescriptorField>{
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final getter in owner.computedGetters)
          getter.name: _DescriptorField(
            name: getter.name,
            type: concreteTypeName(getter.returnType ?? 'Object?'),
          ),
    };
    // `all` is the registry member; every later candidate yields to it and to
    // each name already claimed (`_` prefixed until free) so a declared index
    // or field can never collide with a helper or the registry.
    final used = <String>{'all', '${name}Indexes'};
    String allocate(String candidate) {
      var current = candidate;
      while (!used.add(current)) {
        current = '_$current';
      }
      return current;
    }

    final indexMembers = <String>[];
    for (final index in node.indexes) {
      indexMembers.add(allocate(_indexIdentifier(index.effectiveName)));
    }
    final componentMembers = <String, String>{};
    final componentHelpers = <String, (String, String)>{};
    for (final index in node.indexes) {
      for (final component in index.fields) {
        final identifier = _indexIdentifier(component);
        componentMembers.putIfAbsent(component, () => allocate(identifier));
        componentHelpers.putIfAbsent(component, () {
          final pascal = _pascal(identifier);
          return (allocate('_get$pascal'), allocate('_set$pascal'));
        });
      }
    }
    // A nested path's first segment may be a nullable value container: the
    // generated getter is typed `Object?`, so a null-short-circuiting chain
    // still compiles and reads as `null` when the container is absent.
    final firstSegmentNullable = <String, bool>{
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final field in owner.fields) field.name: field.isNullable,
    };

    return Class((c) {
      c
        ..name = '${name}Indexes'
        ..modifier = ClassModifier.final$
        ..abstract = true
        ..docs.add('/// The declared indexes over [$name] (issue #996).')
        ..docs.add('///')
        ..docs.add('/// One `ZorphyIndex` constant per `@ZorphyIndex` on the')
        ..docs.add('/// entity, in declaration order; the descriptor returns')
        ..docs.add('/// [all].');

      for (final entry in componentMembers.entries) {
        final component = entry.key;
        final member = entry.value;
        final stored = byName[component];
        final field =
            stored ??
            computedByName[component] ??
            (component.contains('.')
                ? _DescriptorField(name: component, type: 'Object?')
                : null);
        if (field == null) {
          throw StateError(
            '$name index names "$component", which is not a visible field; '
            'the resolver reports ZORPHY_E007 before emission',
          );
        }
        final (getter, setter) = componentHelpers[component]!;
        final segments = component.split('.');
        // RFC 6901 pointer for a nested path: `/current/observedAtMillis`
        // (issue #1275). Plain components keep their existing `/$name` pointer.
        final pointer = segments.length == 1
            ? '/$component'
            : '/${segments.join('/')}';
        final accessor = segments.length == 1
            ? 'entity.$component'
            : firstSegmentNullable[segments.first] == true
            ? 'entity.${segments.first}?.${segments.skip(1).join('.')}'
            : 'entity.${segments.join('.')}';
        c.fields.add(
          Field((f) {
            f
              ..name = member
              ..static = true
              ..modifier = FieldModifier.constant
              ..type = referType('ZorphyField<$name, Object?>')
              ..assignment = Code(
                'ZorphyField<$name, Object?>('
                'name: ${dartStringLiteral(component)}, '
                'jsonKey: ${dartStringLiteral(component)}, '
                'pointer: ${dartStringLiteral(pointer)}, '
                'get: $getter, set: $setter)',
              );
          }),
        );
        c.methods.add(
          Method((m) {
            m
              ..name = getter
              ..static = true
              ..returns = referType(
                segments.length == 1 ? field.type : 'Object?',
              )
              ..requiredParameters.add(
                Parameter(
                  (p) => p
                    ..name = 'entity'
                    ..type = referType(name),
                ),
              )
              ..lambda = true
              ..body = Code(accessor);
          }),
        );
        c.methods.add(
          Method((m) {
            m
              ..name = setter
              ..static = true
              ..returns = referType(name)
              ..requiredParameters.addAll([
                Parameter(
                  (p) => p
                    ..name = 'entity'
                    ..type = referType(name),
                ),
                Parameter(
                  (p) => p
                    ..name = 'value'
                    ..type = referType('Object?'),
                ),
              ])
              ..lambda = true
              ..body = Code(
                stored == null
                    ? 'entity'
                    : _rebuild(node, component, field.type),
              );
          }),
        );
      }

      for (var i = 0; i < node.indexes.length; i++) {
        final index = node.indexes[i];
        final member = indexMembers[i];
        final fields = [
          for (final component in index.fields) componentMembers[component]!,
        ];
        c.fields.add(
          Field((f) {
            f
              ..name = member
              ..static = true
              ..modifier = FieldModifier.constant
              ..type = referType('ZorphyIndex<$name>')
              ..assignment = Code(
                'ZorphyIndex<$name>.define('
                'name: ${dartStringLiteral(index.effectiveName)}, '
                'fields: [${fields.join(', ')}]'
                '${index.unique ? ', unique: true' : ''})',
              );
          }),
        );
      }

      c.fields.add(
        Field((f) {
          f
            ..name = 'all'
            ..static = true
            ..modifier = FieldModifier.constant
            ..type = referType('List<ZorphyIndex<$name>>')
            ..assignment = Code('[${indexMembers.join(', ')}]');
        }),
      );
    });
  }
}
