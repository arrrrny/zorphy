/// The IR-native `<Entity>Fields` emitter (arrrrny/zorphy#247).
///
/// For every concrete, non-generic `@ZorphyEntity` / `@ZorphyValue` node this
/// emitter declares a top-level
///
/// ```dart
/// abstract final class <Name>Fields {
///   static const price = ZorphyField<Name, double>(
///     name: 'price', jsonKey: 'price', pointer: '/price',
///     get: _getPrice, set: _setPrice,
///   );
///   ...
///   static const List<ZorphyField<Name, Object?>> all = [id, price, ...];
/// }
/// ```
///
/// — one [ZorphyField] constant per payload field (own fields first, then
/// each ancestor's, the first declaration of a name winning), the private
/// static tear-off helpers those constants reference (the getter reads the
/// field; the setter routes through the class's own `copyWith`), and the
/// `all` registry list the wire round-trip resolves pointers against.
///
/// The emission is 100% `package:code_builder` — no StringBuffer anywhere —
/// and follows the shape [LensEmitter] established for the v3 surface
/// (ISSUE-0230): it reads a [ZorphyNodeIr] and declines abstract roots and
/// intermediates (they have no `copyWith` to rebuild through). The
/// `<Name>Fields` class stays OUT of the entity itself: it is `abstract`
/// and cannot be instantiated, so the surface is static-only
/// (`ProductFields.price`), exactly the issue's shape.
library;

import 'package:code_builder/code_builder.dart';

import '../ast/type_ref.dart';
import '../parser/polymorphic_ir.dart';
import 'emission_name_helpers.dart';

/// Emits the `<Name>Fields` descriptor classes for entity and value nodes.
final class EntityFieldsGenerator {
  /// Creates a fields emitter.
  const EntityFieldsGenerator();

  /// The top-level `<Name>Fields` class for every concrete, non-generic
  /// entity/value node with at least one payload field, as specs the composer
  /// appends to the library fragment.
  List<Spec> fieldsClasses(PolymorphicIr ir) {
    final specs = <Spec>[];
    for (final node in ir.nodes.values) {
      if (!_emittable(node)) continue;
      final fields = _payloadFields(node);
      if (fields.isEmpty) continue;
      final keyField = _compositeKeyField(node, fields);
      specs.add(_buildFieldsClass(node.cleanName, fields, keyField: keyField));
      if (keyField != null) specs.add(_buildKeyFieldClass(node, keyField));
    }
    return specs;
  }

  /// The composite identity of [node] as its ordered component fields, or
  /// `null` when the entity has a scalar identity (or a component is a
  /// computed getter, which has no `ZorphyField` constant to address it by).
  List<ZorphyFieldIr>? _compositeKeyField(
    ZorphyNodeIr node,
    List<ZorphyFieldIr> payload,
  ) {
    if (node.principalKeyFields.length < 2) return null;
    final byName = {for (final field in payload) field.name: field};
    final components = <ZorphyFieldIr>[];
    for (final key in node.principalKeyFields) {
      final field = byName[key];
      if (field == null) return null;
      components.add(field);
    }
    return components;
  }

  /// Only the archetypes the issue names (`@ZorphyEntity`, `@ZorphyValue`),
  /// and only nodes a caller can instantiate and rebuild through `copyWith`:
  /// a concrete, non-generic leaf.
  bool _emittable(ZorphyNodeIr node) =>
      (node.archetype == ArchetypeKind.entity ||
          node.archetype == ArchetypeKind.value) &&
      node.isConcreteLeaf &&
      node.typeParameters.isEmpty;

  /// The node's whole payload — own fields first, then each ancestor's, the
  /// first declaration of a name winning (a covariant redeclaration keeps the
  /// leaf's narrowed type).
  List<ZorphyFieldIr> _payloadFields(ZorphyNodeIr node) {
    final seen = <String>{};
    final fields = <ZorphyFieldIr>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (!seen.add(field.name)) continue;
        fields.add(field);
      }
    }
    return fields;
  }

  Class _buildFieldsClass(
    String className,
    List<ZorphyFieldIr> fields, {
    List<ZorphyFieldIr>? keyField,
  }) {
    // Member names already taken — by the payload fields themselves and by
    // every helper and registry allocated below — so the `all` list and the
    // `_get` / `_set` tear-offs never collide with a field sharing their
    // name (`title` / `Title` included).
    final usedNames = <String>{for (final field in fields) field.name};

    // The JSON-Pointer constant name per field, allocated against the class's
    // own members (the payload field names) so a field named `<x>Pointer`
    // cannot collide with `<x>`'s constant — the SAME allocation the resolver
    // and lens emitters use (review finding on #803). Computed before the
    // helper names below mutate [usedNames].
    final constNames = allocatePointerConstNames(
      usedNames,
      usedNames,
      className,
    );

    // The tear-off helper names, allocated once so the constants and the
    // method declarations reference the SAME (uniqued) spellings.
    final helpers = <String, (String, String)>{
      for (final field in fields)
        field.name: (
          _uniqueHelperName('get', field.name, usedNames),
          _uniqueHelperName('set', field.name, usedNames),
        ),
    };

    // The aggregate registry list is `all` — unless a payload field is named
    // `all`, then it moves to `allFields` (then `$$all`), the same
    // rename-instead-of-collide rule the lens registry applies. A field
    // occupying every candidate loses the registry, not a compiling class.
    String? registryName;
    for (final candidate in const ['all', 'allFields', r'$$all']) {
      if (!usedNames.contains(candidate)) {
        registryName = candidate;
        break;
      }
    }

    final fieldNames = [for (final field in fields) field.name];

    // The composite identity's typed field descriptor, renamed instead of
    // colliding when a payload field already owns `key` (zorphy#997).
    String? keyName;
    if (keyField != null) {
      for (final candidate in const ['key', 'compositeKey', r'$$key']) {
        if (!usedNames.contains(candidate)) {
          keyName = candidate;
          usedNames.add(candidate);
          break;
        }
      }
    }

    return Class((c) {
      c.name = '${className}Fields';
      c.abstract = true;
      c.modifier = ClassModifier.final$;
      c.docs.add('/// Typed field descriptors over [$className] — one');
      c.docs.add('/// `ZorphyField` per payload field, inherited fields');
      c.docs.add('/// included (issue #247).');
      c.docs.add('///');
      c.docs.add('/// Query with the predicate methods, sort with `asc` /');
      if (registryName == null) {
        c.docs.add('/// `desc`.');
      } else {
        c.docs.add('/// `desc`, resolve wire pointers through');
        c.docs.add('/// `${className}Fields.$registryName`.');
      }

      for (final field in fields) {
        final fieldType = _emittedType(field);
        final (getter, setter) = helpers[field.name]!;
        final wireNameArg = field.wireName == null
            ? ''
            : 'wireName: ${dartStringLiteral(field.wireName!)}, ';
        final ignoreArg = field.isIgnored ? 'ignore: true, ' : '';
        c.fields.add(
          Field((f) {
            f.name = field.name;
            f.static = true;
            f.modifier = FieldModifier.constant;
            f.type = referType('ZorphyField<$className, $fieldType>');
            f.assignment = Code(
              'ZorphyField<$className, $fieldType>('
              'name: ${dartStringLiteral(field.name)}, '
              'jsonKey: ${dartStringLiteral(field.wireName ?? field.name)}, '
              'pointer: $className.${constNames[field.name]!}, '
              '$wireNameArg'
              '$ignoreArg'
              'get: $getter, set: $setter)',
            );
          }),
        );
      }

      if (registryName != null) {
        c.fields.add(
          Field((f) {
            f.name = registryName;
            f.static = true;
            // `final`, not `const`: each entry is the typed constant with its
            // value type erased (`asObject`), a getter-built descriptor — and
            // only an erased entry can be written through from this
            // `Object?`-typed slot (zorphy#301). A typed `ZorphyField<T, V>`
            // placed here directly compiles and throws on the first `.set`.
            // The LIST is unmodifiable so a caller cannot remove an entry and
            // break later `byPointer` lookups; writes THROUGH the erased
            // descriptors remain supported. Emitted expanded (argument list
            // split, trailing comma) so that a consumer formatting with
            // `trailing_commas: preserve` keeps this form — the automated
            // attached-multiline form its gate rewrites (arrrrny/zorphy#1372)
            // — while an `automate` consumer collapses it back to the
            // attached form, so default consumers are unaffected (the
            // formatter normalizes to the consumer's policy either way).
            f.modifier = FieldModifier.final$;
            f.type = referType('List<ZorphyField<$className, Object?>>');
            f.assignment = Code(
              'List.unmodifiable(\n'
              '  [\n'
              '${fieldNames.map((n) => '    $n.asObject').join(',\n')},\n'
              '  ],\n'
              ')',
            );
          }),
        );
      }

      if (keyName != null) {
        c.fields.add(
          Field((f) {
            f.name = keyName;
            f.static = true;
            f.modifier = FieldModifier.constant;
            f.type = referType('${className}KeyField');
            f.assignment = Code('${className}KeyField()');
          }),
        );
      }

      for (final field in fields) {
        final fieldType = _emittedType(field);
        final (getter, setter) = helpers[field.name]!;

        c.methods.add(
          Method((m) {
            m.name = getter;
            m.static = true;
            m.returns = referType(fieldType);
            m.requiredParameters.add(
              Parameter((p) {
                p.name = 'root';
                p.type = referType(className);
              }),
            );
            m.lambda = true;
            m.body = Code('root.${field.name}');
          }),
        );

        c.methods.add(
          Method((m) {
            m.name = setter;
            m.static = true;
            m.returns = referType(className);
            m.requiredParameters.add(
              Parameter((p) {
                p.name = 'root';
                p.type = referType(className);
              }),
            );
            m.requiredParameters.add(
              Parameter((p) {
                p.name = 'value';
                p.type = referType(fieldType);
              }),
            );
            m.lambda = true;
            m.body = Code('root.copyWith(${field.name}: value)');
          }),
        );
      }
    });
  }

  /// The `<Entity>KeyField` class: the typed predicate/sort surface of a
  /// COMPOSITE principal key (zorphy#997).
  ///
  /// `equals` takes one REQUIRED named parameter per component, so a partial
  /// key does not compile; `isIn` is the disjunction of those predicates, so
  /// it keeps the ordinary `or`/`and`/`eq` wire form; `asc`/`desc` order
  /// lexicographically by the declared component order.
  Class _buildKeyFieldClass(ZorphyNodeIr node, List<ZorphyFieldIr> keyFields) {
    final className = node.cleanName;
    final keyType = '${(node.root ?? node).cleanName}Key';

    final fieldsClass = '${node.cleanName}Fields';
    String components(String Function(ZorphyFieldIr) render) =>
        keyFields.map(render).join(', ');

    return Class((c) {
      c.name = '${className}KeyField';
      c.modifier = ClassModifier.final$;
      c.docs.add('/// The composite principal-key field of [$className]');
      c.docs.add('/// (zorphy#997).');
      c.constructors.add(Constructor((ctor) => ctor.constant = true));

      c.methods.add(
        Method((m) {
          m
            ..name = 'equals'
            ..returns = referType('ZorphyFilter<$className>')
            ..optionalParameters.addAll([
              for (final field in keyFields)
                Parameter((p) {
                  p
                    ..name = field.name
                    ..named = true
                    ..required = true
                    ..type = referType(_emittedType(field));
                }),
            ])
            ..body = Code(
              'return ZorphyAnd<$className>(<ZorphyFilter<$className>>['
              '${components((field) => '$fieldsClass.${field.name}.equals(${field.name})')}'
              ']);',
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'isIn'
            ..returns = referType('ZorphyFilter<$className>')
            ..requiredParameters.add(
              Parameter((p) {
                p
                  ..name = 'keys'
                  ..type = referType('Iterable<$keyType>');
              }),
            )
            ..body = Code(
              'return ZorphyOr<$className>(['
              'for (final key in keys) '
              'equals(${components((field) => '${field.name}: key.${field.name}')}),'
              ']);',
            );
        }),
      );

      for (final descending in const [false, true]) {
        final method = descending ? 'desc' : 'asc';
        c.methods.add(
          Method((m) {
            m
              ..name = method
              ..returns = referType('ZorphyKeySort<$className>')
              ..optionalParameters.add(
                Parameter((p) {
                  p
                    ..name = 'nullsFirst'
                    ..named = true
                    ..type = referType('bool')
                    ..defaultTo = const Code('false');
                }),
              )
              ..body = Code(
                'return ZorphyKeySort<$className>('
                'components: ['
                '${components((field) => '$fieldsClass.${field.name}.asObject')}'
                '], '
                '${descending ? 'descending: true, ' : ''}'
                'nullsFirst: nullsFirst);',
              );
          }),
        );
      }
    });
  }

  /// The field's declared type, `$`-stripped, nullability spelled out.
  String _emittedType(ZorphyFieldIr field) =>
      concreteTypeName(field.emitsQuestionMark ? '${field.type}?' : field.type);

  /// Allocates a helper name (`_get<X>` / `_set<X>`) no member already uses,
  /// registered in [used] as it is claimed.
  String _uniqueHelperName(String prefix, String fieldName, Set<String> used) {
    var candidate = '_$prefix${pascalCase(fieldName)}';
    while (used.contains(candidate)) {
      candidate = '_$candidate';
    }
    used.add(candidate);
    return candidate;
  }
}
