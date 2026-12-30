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
    // The resolved hops of every dotted path component, attached by the
    // hierarchy resolver (issue #1275): each hop's type and nullability drive
    // the accessor chain and the write bridge.
    final pathSegments = <String, List<ZorphyIndexPathSegment>>{
      for (final index in node.indexes)
        for (final entry in index.pathSegments.entries) entry.key: entry.value,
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
        final computed = computedByName[component];
        final path = pathSegments[component];
        final nested = component.contains('.');
        if (nested && path == null) {
          throw StateError(
            '$name index names "$component", whose resolved path segments '
            'are missing; the hierarchy resolver attaches them before '
            'emission',
          );
        }
        if (!nested && stored == null && computed == null) {
          throw StateError(
            '$name index names "$component", which is not a visible field; '
            'the resolver reports ZORPHY_E007 before emission',
          );
        }
        final field = stored ?? computed;
        final firstWritable = nested && byName[path!.first.name] != null;
        final (getter, setter) = componentHelpers[component]!;
        // RFC 6901 pointer for a nested path: `/current/observedAtMillis`
        // (issue #1275). Plain components keep their existing `/$name` pointer.
        final pointer = nested
            ? '/${component.split('.').join('/')}'
            : '/$component';
        final accessor = nested ? _nestedAccessor(path!) : 'entity.$component';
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
              ..returns = referType(nested ? 'Object?' : field!.type)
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
              ..lambda = !(nested && firstWritable)
              ..body = Code(
                nested && !firstWritable
                    ? 'entity'
                    : nested
                    ? _nestedSetter(node, path!, firstWritable: firstWritable)
                    : stored == null
                    ? 'entity'
                    : _rebuild(
                        node,
                        component,
                        field!.type,
                        localQualNames: localQualNames,
                      ),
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

  /// `entity.current?.price.amount` — the getter chain of a nested path, with
  /// `?.` at every hop whose receiver is nullable (issue #1275).
  ///
  /// The chain's static type is the leaf's, but the emitted getter is typed
  /// `Object?`: a null-aware hop short-circuits to `null`, so the widened
  /// return type is what keeps the generated part compiling.
  String _nestedAccessor(List<ZorphyIndexPathSegment> path) {
    var expression = refer('entity').property(path.first.name);
    for (var i = 1; i < path.length; i++) {
      final name = path[i].name;
      expression = path[i - 1].isNullable
          ? expression.nullSafeProperty(name)
          : expression.property(name);
    }
    return expression.accept(DartEmitter()).toString();
  }

  /// The write bridge of a nested path (issue #1275): guard every nullable
  /// container into a local, rebuild the leaf outward through `copyWith`, then
  /// rebuild the entity itself.
  ///
  /// A null container yields the entity unchanged: there is no constructor
  /// knowledge to materialize the missing intermediate, so the write cannot
  /// apply. [firstWritable] is false when the path starts on a computed getter,
  /// which has no `copyWith` parameter to rebuild through.
  String _nestedSetter(
    ZorphyNodeIr node,
    List<ZorphyIndexPathSegment> path, {
    required bool firstWritable,
  }) {
    if (!firstWritable) return 'entity';
    final lines = <String>[];
    final containers = <String>[];
    final locals = <String>{};
    var current = 'entity';
    for (var i = 0; i < path.length - 1; i++) {
      final expression = '$current.${path[i].name}';
      if (path[i].isNullable) {
        var local = '_${path[i].name}';
        while (!locals.add(local)) {
          local = '_$local';
        }
        lines
          ..add('final $local = $expression;')
          ..add('if ($local == null) return entity;');
        containers.add(local);
        current = local;
      } else {
        containers.add(expression);
        current = expression;
      }
    }
    var inner = helpers.narrowingCast(
      'value',
      concreteTypeName(path.last.type),
    );
    for (var i = path.length - 2; i >= 0; i--) {
      inner = '${containers[i]}.copyWith(${path[i + 1].name}: $inner)';
    }
    lines.add(
      'return ${_rebuild(node, path.first.name, concreteTypeName(path.first.type), value: inner, cast: false, localQualNames: localQualNames)};',
    );
    return lines.join('\n');
  }
}
