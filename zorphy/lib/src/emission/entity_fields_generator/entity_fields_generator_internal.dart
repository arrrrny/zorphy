// Key-field class builder and small name/type helpers extracted from
// EntityFieldsGenerator.
///
// Part of entity_fields_generator.dart; see the facade for the public
// fieldsClasses entry point.
part of '../entity_fields_generator.dart';

/// Static builders/helpers moved out of [EntityFieldsGenerator] to respect the
/// module LOC ceiling.
class _EntityFieldsGeneratorInternal {
  /// The `<Entity>KeyField` class: the typed predicate/sort surface of a
  /// COMPOSITE principal key (zorphy#997).
  ///
  /// `equals` takes one REQUIRED named parameter per component, so a partial
  /// key does not compile; `isIn` is the disjunction of those predicates, so
  /// it keeps the ordinary `or`/`and`/`eq` wire form; `asc`/`desc` order
  /// lexicographically by the declared component order.
  static Class _buildKeyFieldClass(
    ZorphyNodeIr node,
    List<ZorphyFieldIr> keyFields,
  ) {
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
  static String _emittedType(ZorphyFieldIr field) =>
      concreteTypeName(field.emitsQuestionMark ? '${field.type}?' : field.type);

  /// Allocates a helper name (`_get<X>` / `_set<X>`) no member already uses,
  /// registered in [used] as it is claimed.
  static String _uniqueHelperName(
    String prefix,
    String fieldName,
    Set<String> used,
  ) {
    var candidate = '_$prefix${pascalCase(fieldName)}';
    while (used.contains(candidate)) {
      candidate = '_$candidate';
    }
    used.add(candidate);
    return candidate;
  }
}
