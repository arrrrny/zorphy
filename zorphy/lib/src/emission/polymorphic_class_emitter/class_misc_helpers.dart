/// Miscellaneous helpers: type names and sentinel declarations.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// Lowers `$`-prefixed class names the way every other generator does.
String _lowerType(String type) => type.replaceAll(r'$', '');

/// Whether [field] is a plain `dynamic` field (no `?`, no type arguments).
///

/// The `extends`-clause spelling of [parent] as seen from [child]
/// (issue #231): the bare name for a non-generic parent, the parent name
/// bound with the CHILD's own type parameters for a generic one —
/// `AsyncSlice<T>` under `class SliceData<T>`. [isEmittableChild] has
/// already guaranteed the arities match.
String _superTypeName(ZorphyNodeIr parent, ZorphyNodeIr child) {
  if (parent.typeParameters.isEmpty) return parent.cleanName;
  return '${parent.cleanName}<${PolymorphicClassEmitter.bareParameterNames(child.typeParameters).join(', ')}>';
}

/// The bare name of one type-parameter declaration:
/// `'T extends num'` -> `'T'`.
String _bareName(String parameter) {
  final separator = parameter.indexOf(' extends ');
  return separator == -1
      ? parameter.trim()
      : parameter.substring(0, separator).trim();
}

extension _PolymorphicClassMiscHelpers on PolymorphicClassEmitter {
  /// The library-level `_sentinel` the emitted `copyWith` parameters default
  /// to, as the specs that declare it: a distinct private [sentinelType] class
  /// plus its canonical const [sentinel] instance.
  ///
  /// The sentinel must be a DECLARATION, not a bare identifier: `Object note =
  /// _sentinel` does not compile unless `_sentinel` exists, and a per-class
  /// private constant would be invisible to the leaf that needs it. And it must
  /// be an instance of a DEDICATED type, not a plain `Object()`: Dart
  /// canonicalizes const objects, so a `const Object()` a caller passes would be
  /// `identical` to the sentinel and the method would read an explicit value as
  /// omission. A private class no caller can construct keeps `identical(...)`
  /// meaning exactly "the argument was omitted".
  ///
  /// ONE declaration per library: a caller combining several [emitNode]
  /// fragments into one library emits these specs once, not per fragment.
  List<Spec> _sentinelDeclarations() {
    return [
      Class((c) {
        c.name = sentinelType;
        c.modifier = ClassModifier.final$;
        c.constructors.add(
          Constructor((ctor) {
            ctor.constant = true;
          }),
        );
      }),
      Field((f) {
        f.name = sentinel;
        f.modifier = FieldModifier.constant;
        f.type = referType('Object');
        f.assignment = Code('$sentinelType()');
      }),
      // The carrier's identity test must not be shadowed by a carrier
      // parameter that happens to be named `identical` (a `dynamic`/nullable
      // field of that name emits `Object? identical`, which would make a bare
      // `identical(...)` call resolve to the parameter and fail to compile —
      // review finding on #435). Route the test through this library-private
      // top-level helper, whose name no field parameter can shadow.
      Method((m) {
        m
          ..name = '_zorphyCopyWithIdentical'
          ..returns = refer('bool')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'a'
                ..type = refer('Object?'),
            ),
          )
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'b'
                ..type = refer('Object?'),
            ),
          )
          ..body = const Code('return identical(a, b);');
      }),
    ];
  }
}

/// The library-level `copyWith` sentinel declarations, exposed to a composer
/// that must emit them without a non-intent hierarchy to carry them (issue
/// #1137: an intent-only library).
extension PolymorphicClassSentinelDeclarations on PolymorphicClassEmitter {
  /// The sentinel type, its const instance, and the identity helper the
  /// `copyWith` carriers reference.
  List<Spec> sentinelDeclarations() => _sentinelDeclarations();
}

/// Whether [node] is a concrete leaf WITHIN its own library — no subtype is
/// declared in the same library. A cross-library base whose only subtypes are
/// foreign is a local leaf (it emits its own `copyWith` getter); a base with
/// a same-library subtype is a sealed intermediate (no getter).
bool _isLocalLeaf(ZorphyNodeIr node) {
  final prefix = _libraryPrefix(node);
  for (final child in node.directSubTypes) {
    if (_libraryPrefix(child) == prefix) return false;
  }
  return true;
}

/// Whether [node] is a NON-LEAF base that is extended from ANOTHER library:
/// it has at least one subtype declared in a different library. Such a base
/// must be emitted `base` (not `sealed`/`final`) and gets an abstract
/// `copyWith` getter + its `XCopyWith` interface — but NO concrete carrier
/// impl, because the impl would call the base's non-existent `fromTrusted`
/// (an abstract type cannot be constructed). #1399.
bool _isCrosslibBase(ZorphyNodeIr node) {
  if (node.isConcreteLeaf) return false;
  return node.directSubTypes.any(
    (child) => _libraryPrefix(child) != _libraryPrefix(node),
  );
}

/// The `libraryUri` part of a node's `qualifiedName` (`libraryUri#ClassName`).
String _libraryPrefix(ZorphyNodeIr node) {
  final separator = node.qualifiedName.indexOf('#');
  return separator == -1
      ? node.qualifiedName
      : node.qualifiedName.substring(0, separator);
}

/// Split a type-argument list on top-level commas (one level of nesting is
/// enough for bounds; a nested generic is compared as its own text).
List<String> _splitTypeArgs(String inner) {
  final parts = <String>[];
  final buffer = StringBuffer();
  var depth = 0;
  for (final char in inner.split('')) {
    if (char == '<') depth++;
    if (char == '>') depth--;
    if (char == ',' && depth == 0) {
      parts.add(buffer.toString().trim());
      buffer.clear();
    } else {
      buffer.write(char);
    }
  }
  final last = buffer.toString().trim();
  if (last.isNotEmpty) parts.add(last);
  return parts;
}
