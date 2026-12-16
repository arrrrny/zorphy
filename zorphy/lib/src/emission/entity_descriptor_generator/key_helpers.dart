/// Principal-key validation and decoding bodies.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

/// The body of the generated canonical key segment — `name^@tag value|`
/// with BOTH the name and the value length-prefixed, and a tag that keeps a
/// null component distinct from the literal text it would otherwise share:
/// `sku: null` and `sku: '~null'` must not collide (null is `~`, any text is
/// `=`).
///
/// The prefix is what makes the digest unambiguous: without it, components
/// `('a', 'bc')` and `('ab', 'c')` would encode identically. Nothing here
/// reads a clock, a random source or [Object.hashCode], so the digest is
/// reproducible across isolates, runs and machines.
const String _keySegmentBody =
    "final text = value == null ? '' : value.toString();\n"
    "final tag = value == null ? '~' : '=';\n"
    r"return '${field.length}:$field^@$tag${text.length}:$text|';";

extension _EntityDescriptorKeys on EntityDescriptorGenerator {
  /// The body of the generated `validateKey` (issue #843).
  ///
  /// A component whose declared type is NON-nullable cannot violate — the
  /// constructor already guaranteed it — so no check is emitted for it. That is
  /// not an optimization: an `entity.sellerId == null` test on a non-nullable
  /// getter is an `unnecessary_null_comparison`, which rule 2 of the
  /// constitution turns red under `dart analyze --fatal-infos`. The nullable
  /// component of a composite identity is exactly what this guard exists for.
  String _validateKeyBody(
    String name,
    List<_DescriptorField> keyDescriptors, {
    Map<String, String> pointerConsts = const {},
  }) {
    final checks = <String>[];
    for (final field in keyDescriptors) {
      if (!field.type.endsWith('?')) continue;
      final expected = field.type.substring(0, field.type.length - 1);
      checks.add(
        'if (entity.${field.name} == null) {\n'
        '  violations.add(const FieldViolation('
        'path: ${_pointerOf(pointerConsts, name, field)}, '
        'expected: ${dartStringLiteral(expected)}, '
        "actual: 'null', "
        "code: 'missing_principal_key'));\n"
        '}',
      );
    }
    return 'final violations = <FieldViolation>[];\n'
        '${checks.join('\n')}'
        '${checks.isEmpty ? '' : '\n'}'
        'if (violations.isEmpty) return const BoundaryOk<void>(null);\n'
        'return BoundaryErr<void>(targetType: ${dartStringLiteral(name)}, '
        'violations: List<FieldViolation>.unmodifiable(violations));';
  }

  /// The body of the generated `decodeKey` (zorphy#997).
  ///
  /// The inverse of `encodeKey`: each component is read from the wire map and
  /// checked against its DECLARED type, so a missing or ill-typed component is
  /// a [FieldViolation] at its own pointer instead of a cast error. A nullable
  /// component accepts `null` (absence and `null` are the same wire value); a
  /// non-nullable one reports `missing_principal_key`. The record is built only
  /// after every check passed, so `BoundaryOk` always carries a complete,
  /// well-typed identity.
  String _decodeKeyBody(
    String name,
    List<_DescriptorField> keyDescriptors, {
    Map<String, String> pointerConsts = const {},
  }) {
    // Locals are INDEX-based (`c0`, `c1`, …), never named after the component:
    // a component named `key` would emit `final key = key['key'];`
    // (`referenced_before_declaration`) and one named `violations` would
    // collide with the violations list (`duplicate_definition`), leaving a
    // generated descriptor that does not compile. The JSON pointer and the
    // record labels keep the real field name.
    final lines = <String>['final violations = <FieldViolation>[];'];
    final locals = <String>[];
    for (final (index, field) in keyDescriptors.indexed) {
      final local = 'c$index';
      locals.add(local);
      final component = field.name;
      final type = field.type;
      final nullable = type.endsWith('?');
      final present = nullable ? type.substring(0, type.length - 1) : type;
      lines.add('final $local = key[${dartStringLiteral(component)}];');
      if (nullable) {
        // A nullable component accepts `null` (absence and null are the same
        // wire value), so only a PRESENT, ill-typed value violates — the
        // `== null` test below would be dead code inside an `is! T?` branch.
        lines
          ..add('if ($local != null && $local is! $present) {')
          ..add(
            '  violations.add(FieldViolation('
            'path: ${_pointerOf(pointerConsts, name, field)}, '
            'expected: ${dartStringLiteral(type)}, '
            'actual: $local.runtimeType.toString(), '
            "code: 'invalid_principal_key'));",
          )
          ..add('}');
      } else {
        lines
          ..add('if ($local is! $type) {')
          ..add(
            '  violations.add(FieldViolation('
            'path: ${_pointerOf(pointerConsts, name, field)}, '
            'expected: ${dartStringLiteral(type)}, '
            "actual: $local == null ? 'null' : $local.runtimeType.toString(), "
            "code: $local == null ? 'missing_principal_key' "
            ": 'invalid_principal_key'));",
          )
          ..add('}');
      }
    }
    lines
      ..add('if (violations.isNotEmpty) {')
      ..add(
        '  return BoundaryErr(targetType: ${dartStringLiteral(name)}, '
        'violations: List<FieldViolation>.unmodifiable(violations));',
      )
      ..add('}');
    if (keyDescriptors.length == 1) {
      final field = keyDescriptors.single;
      lines.add(
        'return BoundaryOk(${helpers.narrowingCast(locals.single, field.type)});',
      );
    } else {
      final components = [
        for (final (index, field) in keyDescriptors.indexed)
          '${field.name}: ${helpers.narrowingCast(locals[index], field.type)}',
      ];
      lines.add('return BoundaryOk((${components.join(', ')}));');
    }
    return lines.join('\n');
  }
}
