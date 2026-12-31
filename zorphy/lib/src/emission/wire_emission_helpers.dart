/// Shared emission helpers — the `Set` wire sort comparator and the
/// `unknownEnumValue` fallback matcher — extracted once from their verbatim
/// copies in the boundary codec emitter and the polymorphic patch emitter
/// (issue #1579).
///
/// Both emitters normalize their type spelling before calling. The boundary
/// codec carries the v3 `$` generator prefix on its types and strips it with
/// `_strip` at the call site; the patch path carries concrete, `$`-free types
/// and must not gain a `$` strip, so the `$` strip stays at the boundary call
/// site. The single trailing nullable `?` is part of the resolved enum identity
/// and is stripped here for both. The sort rule itself is pure over the element
/// it is given (the caller passes it trimmed and `$`-stripped).
library;

/// The sort comparator for a `Set` field's wire list: `''` to keep the default
/// `..sort()`, an explicit comparator for `bool` (it is not `Comparable`), or
/// `null` to keep insertion order (a nested node, a type parameter, a nullable
/// element or any other scalar could throw or change the value when sorted —
/// `Uri` in particular must never reach the default `..sort()`).
///
/// [element] is the element type, already trimmed and `$`-stripped by the
/// caller; a trailing `?` (nullable element) is detected here and keeps
/// insertion order, as does any non-enum, non-orderable element. [isEnum] says
/// whether that element is one of the field's enum types.
String? setSortComparator(String element, {required bool isEnum}) {
  if (element.endsWith('?')) return null;
  if (isEnum) return '';
  if (element == 'bool') {
    return '(a, b) => (a == true ? 1 : 0) - (b == true ? 1 : 0)';
  }
  return const {
        'String',
        'int',
        'double',
        'num',
        'DateTime',
        'Duration',
      }.contains(element)
      ? ''
      : null;
}

/// The `unknownEnumValue` fallback matching [enumType]'s complete resolved
/// enum identity, or `null` when the fallback names a different enum (or no
/// enum at all). An `unknownValue:` argument must be assignable to `E?`, so a
/// prefixed `p.E.unknown` matches only `p.E` — never a local `E` — and a
/// field-level fallback (`ValueEnum.unknown`) is only forwarded to readers of
/// its own enum, never to a `Map<KeyEnum, ValueEnum>` key reader of another
/// enum type.
///
/// A single trailing nullable `?` is stripped from [enumType]; the v3 `$`
/// generator prefix is the caller's normalization (the boundary codec strips
/// it with `_strip`, the patch path's types are concrete). Otherwise [enumType]
/// is the complete resolved identity.
String? enumFallbackFor(String? unknownEnumValue, String enumType) {
  if (unknownEnumValue == null) return null;
  final memberDot = unknownEnumValue.lastIndexOf('.');
  if (memberDot <= 0) return null;
  final qualifier = unknownEnumValue.substring(0, memberDot).trim();
  final bare = enumType.trim();
  final normalized = bare.endsWith('?')
      ? bare.substring(0, bare.length - 1).trim()
      : bare;
  return qualifier == normalized ? unknownEnumValue : null;
}
