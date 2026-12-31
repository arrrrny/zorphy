/// Value coercion: the scalar and collection reads a patch `fromWire` makes
/// before a field has a value (#838).
///
/// Part of `patch_wire.dart`; see [ZorphyPatchWire] for the facade these
/// bodies sit behind. Every read is an `is` test on the `Object?` the wire
/// handed over, so a wrong shape appends a [FieldViolation] instead of throwing.
part of '../patch_wire.dart';

/// A short, bounded description of [value] for a violation's `actual`.
String _describe(Object? value) {
  if (value == null) return 'null';
  final text = value.toString();
  final clipped = text.length > 60 ? '${text.substring(0, 60)}…' : text;
  return '${value.runtimeType} ("$clipped")';
}

/// [value] as a [T], or a violation at [path]. See [ZorphyPatchWire.as].
T? _as<T>(
  Object? value,
  String path,
  List<FieldViolation> violations, {
  bool nullable = false,
}) {
  if (value == null && !nullable) {
    violations.add(FieldViolation(path: path, expected: '$T', actual: 'null'));
    return null;
  }
  if (value is T) return value;
  if (value == null) return null;
  violations.add(
    FieldViolation(path: path, expected: '$T', actual: _describe(value)),
  );
  return null;
}

/// [value] as a [num]. See [ZorphyPatchWire.asNum].
num? _asNum(Object? value, String path, List<FieldViolation> violations) {
  if (value is num) return value;
  violations.add(
    FieldViolation(path: path, expected: 'num', actual: _describe(value)),
  );
  return null;
}

/// [value] as a `double`. See [ZorphyPatchWire.asDouble].
double? _asDouble(Object? value, String path, List<FieldViolation> violations) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  violations.add(
    FieldViolation(path: path, expected: 'double', actual: _describe(value)),
  );
  return null;
}

/// [value] as a [DateTime]. See [ZorphyPatchWire.asDateTime].
DateTime? _asDateTime(
  Object? value,
  String path,
  List<FieldViolation> violations,
) {
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    // DateTime.tryParse NORMALIZES out-of-range components: 2020-01-42
    // becomes 2020-02-11, 25:00 becomes 01:00 the next day. A corrupt wire
    // value must be a violation, never a silently different instant (#215).
    if (parsed != null && _hasValidIsoCalendar(value)) return parsed;
  }
  violations.add(
    FieldViolation(
      path: path,
      expected: 'DateTime (ISO-8601 String)',
      actual: _describe(value),
    ),
  );
  return null;
}

/// [value] as a [Duration]. See [ZorphyPatchWire.asDuration].
Duration? _asDuration(
  Object? value,
  String path,
  List<FieldViolation> violations,
) {
  if (value is Duration) return value;
  if (value is int) return Duration(microseconds: value);
  violations.add(
    FieldViolation(
      path: path,
      expected: 'Duration (microseconds int)',
      actual: _describe(value),
    ),
  );
  return null;
}

/// [value] as a [Uri]. See [ZorphyPatchWire.asUri].
Uri? _asUri(Object? value, String path, List<FieldViolation> violations) {
  if (value is Uri) return value;
  if (value is String) {
    final parsed = Uri.tryParse(value);
    if (parsed != null) return parsed;
  }
  violations.add(
    FieldViolation(
      path: path,
      expected: 'Uri (String)',
      actual: _describe(value),
    ),
  );
  return null;
}

/// [value] as a [Uint8List]. See [ZorphyPatchWire.asUint8List].
Uint8List? _asUint8List(
  Object? value,
  String path,
  List<FieldViolation> violations,
) {
  if (value is Uint8List) return value;
  if (value is List<int>) {
    // `Uint8List.fromList` masks out-of-range elements with `& 0xFF`, so
    // [-1, 300] would decode as [255, 44] with zero violations; a corrupt
    // wire value must be a violation, never a silent wrap (#1561). A real
    // Uint8List is fast-pathed above and cannot hold an out-of-range element,
    // so it needs no per-element check.
    for (final byte in value) {
      if (byte < 0 || byte > 255) {
        violations.add(
          FieldViolation(
            path: path,
            expected: 'Uint8List (List<int> bytes 0-255)',
            actual: _describe(value),
          ),
        );
        return null;
      }
    }
    return Uint8List.fromList(value);
  }
  if (value is String) {
    try {
      return base64Decode(value);
    } on FormatException {
      // Falls through to the violation below: a corrupt base64 is a wire
      // error, never a thrown exception at the trust boundary.
    }
  }
  violations.add(
    FieldViolation(
      path: path,
      expected: 'Uint8List (base64 String)',
      actual: _describe(value),
    ),
  );
  return null;
}

/// A [Map] key of [K] parsed from its JSON string spelling.
///
/// [enumValues] is the enum's constant list when [K] is an enum: a name can
/// only be resolved against it, since a generic [K] carries no values.
K? _mapKey<K>(
  Object? value,
  String path,
  List<FieldViolation> violations, [
  List<K>? enumValues,
]) {
  if (value is K) return value;
  if (value is String) {
    Object? parsed;
    if (K == int) {
      parsed = int.tryParse(value);
    } else if (K == double) {
      parsed = double.tryParse(value);
    } else if (K == num) {
      parsed = num.tryParse(value);
    } else if (K == bool) {
      parsed = value == 'true' ? true : (value == 'false' ? false : null);
    } else if (K == Duration) {
      final micros = int.tryParse(value);
      parsed = micros == null ? null : Duration(microseconds: micros);
    } else if (K == Uri) {
      parsed = Uri.tryParse(value);
    } else if (K == DateTime) {
      // DateTime.tryParse normalizes an out-of-range calendar component
      // ('2020-01-42' -> 2020-02-11), so a map KEY is validated for calendar
      // range before its parse is trusted (#1445), as _asDateTime already does.
      parsed = _hasValidIsoCalendar(value) ? DateTime.tryParse(value) : null;
    } else if (enumValues != null) {
      for (final candidate in enumValues) {
        if (candidate is Enum && candidate.name == value) return candidate;
      }
    }
    if (parsed is K) return parsed;
  }
  violations.add(
    FieldViolation(path: path, expected: '$K key', actual: _describe(value)),
  );
  return null;
}

/// The wire spelling of one [Map] key.
///
/// A JSON object only accepts String keys, so every supported key type gets a
/// String spelling that [_mapKey] parses back: an enum its name, a `Duration`
/// its microsecond count, a `Uri`/`DateTime` their canonical strings, and the
/// primitives their `toString`. A key type with no round-trip, and a `null`
/// key (which has no JSON spelling and would collide with the string key
/// "null"), is refused here rather than silently corrupting the wire.
String _mapKeyOf<K>(K key) {
  if (key == null) {
    throw ArgumentError.value(
      key,
      'key',
      'a null Map key has no JSON spelling and collides with the string key '
          '"null"; refusing to encode it would silently merge or drop entries',
    );
  }
  if (key is String) return key;
  if (key is Enum) return key.name;
  if (key is Duration) return key.inMicroseconds.toString();
  if (key is Uri) return key.toString();
  if (key is DateTime) return key.toIso8601String();
  if (key is num || key is bool) {
    return key.toString();
  }
  throw ArgumentError.value(
    key,
    'key',
    'unsupported Map key type (no JSON round-trip): ${key.runtimeType}',
  );
}

/// [value] as one of [values] by name. See [ZorphyPatchWire.enumByName].
///
/// When [unknownValue] is given and [mode] is not strict, an unrecognized wire
/// name resolves to [unknownValue] without recording a violation (issue #1275):
/// a forward-compatible consumer can decode a payload carrying a newer enum
/// member without failing the whole object. Strict mode still records the
/// violation so strict validation never silently accepts unknown names.
E? _enumByName<E extends Enum>(
  List<E> values,
  Object? value,
  String path,
  List<FieldViolation> violations, {
  E? unknownValue,
  ZorphyWireMode mode = ZorphyWireMode.tolerant,
}) {
  if (value is E && values.contains(value)) return value;
  if (value is String) {
    for (final candidate in values) {
      if (candidate.name == value) return candidate;
    }
    if (unknownValue != null && mode != ZorphyWireMode.strict) {
      return unknownValue;
    }
  }
  violations.add(
    FieldViolation(
      path: path,
      expected: 'one of: ${values.map((e) => e.name).join(', ')}',
      actual: _describe(value),
    ),
  );
  return null;
}

/// [value] as a `Map<String, Object?>`. See [ZorphyPatchWire.asObject].
Map<String, Object?>? _asObject(
  Object? value,
  String path,
  List<FieldViolation> violations,
) {
  if (value is Map<String, Object?>) return value;
  violations.add(
    FieldViolation(
      path: path,
      expected: 'Map<String, Object?>',
      actual: _describe(value),
    ),
  );
  return null;
}

/// A `String` map key. See [ZorphyPatchWire.stringKey].
String? _stringKey(
  Object? value,
  String path,
  List<FieldViolation> violations,
) => _as<String>(value, path, violations);

/// The atomic list [raw] carries. See [ZorphyPatchWire.listValue].
List<E>? _listValue<E>(
  Object? raw,
  String path,
  List<FieldViolation> violations,
  E? Function(Object? value, String path, List<FieldViolation> violations)
  decodeElement,
) {
  if (raw is! List) {
    violations.add(
      FieldViolation(path: path, expected: 'List<$E>', actual: _describe(raw)),
    );
    return null;
  }
  final before = violations.length;
  final items = <E>[];
  for (var i = 0; i < raw.length; i++) {
    final elementBefore = violations.length;
    final decoded = decodeElement(raw[i], '$path/$i', violations);
    // A clean read of a nullable element answers null too. Track SUCCESS
    // with the violation count, never the decoded value (#215).
    if (violations.length == elementBefore) items.add(decoded as E);
  }
  if (violations.length != before) return null;
  return items;
}

/// The atomic map [raw] carries. See [ZorphyPatchWire.mapValue].
Map<K, V>? _mapValue<K, V>(
  Object? raw,
  String path,
  List<FieldViolation> violations, {
  required K? Function(
    Object? value,
    String path,
    List<FieldViolation> violations,
  )
  decodeKey,
  required V? Function(
    Object? value,
    String path,
    List<FieldViolation> violations,
  )
  decodeValue,
}) {
  if (raw is! Map) {
    violations.add(
      FieldViolation(
        path: path,
        expected: 'Map<$K, $V>',
        actual: _describe(raw),
      ),
    );
    return null;
  }
  final before = violations.length;
  final out = <K, V>{};
  for (final entry in raw.entries) {
    final entryPath = '$path/${_pointerToken(entry.key)}';
    final key = decodeKey(entry.key, entryPath, violations);
    final value = decodeValue(entry.value, entryPath, violations);
    if (violations.length == before) {
      out[key as K] = value as V;
    }
  }
  if (violations.length != before) return null;
  return out;
}

// ISO-8601 matchers behind `_hasValidIsoCalendar`, hoisted to top level so
// the patterns compile once (ENG02). Both anchor the whole string and share a
// group layout: 1 year, 2 month, 3 day, 4 hour, 5 minute, 6 second, 7 timezone
// (whole token), 8 offset sign, 9 offset hour, 10 offset minute.
//
// The extended form allows `-` date separators and `:` in the time; the compact
// form concatenates the date and allows optional `:` in the time. Both spellings
// are ones `DateTime.tryParse` accepts, so both are modelled — a shape that is
// not modelled here would otherwise fall through to tryParse's normalization
// (#1445, #1560).
final _isoExtendedPattern = RegExp(
  r'^([+-]?\d{4,6})-(\d{2})-(\d{2})'
  r'(?:[T ](\d{2})(?::?(\d{2})(?::?(\d{2})(?:[,.]\d+)?)?)?)?'
  r'((?:Z|([+-])(\d{2})(?::?(\d{2}))?))?$',
);
final _isoCompactPattern = RegExp(
  r'^([+-]?\d{4,6})(\d{2})(\d{2})'
  r'(?:[T ](\d{2})(?::?(\d{2})(?::?(\d{2})(?:[,.]\d+)?)?)?)?'
  r'((?:Z|([+-])(\d{2})(?::?(\d{2}))?))?$',
);

int _isoGroupOrZero(RegExpMatch match, int group) =>
    match.group(group) == null ? 0 : int.parse(match.group(group)!);

/// Whether [value]'s ISO-8601 calendar components are in range.
///
/// `DateTime.tryParse` normalizes an out-of-range component instead of
/// rejecting it, so a wire string must be checked before its parse is trusted
/// (#215). The matcher anchors the whole string and covers every ISO-8601
/// spelling `tryParse` accepts — extended and compact, signed/unsigned
/// 4-6 digit years, optional time with fraction, and `Z`/`±HH[:MM]` offsets —
/// then validates every component (month/day incl. leap years, hour 0-23,
/// minute/second 0-59, offset hour 0-23 / minute 0-59). A string it does not
/// fully match is rejected rather than left to `tryParse`'s normalization
/// (#1560): compact+time and signed-year dates such as `20200142T120000Z` or
/// `+002020-01-42` used to fall through and be silently normalized, and an
/// offset like `+24:00` used to be ignored.
bool _hasValidIsoCalendar(String value) {
  for (final pattern in <RegExp>[_isoExtendedPattern, _isoCompactPattern]) {
    final match = pattern.firstMatch(value);
    if (match == null) continue;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final hour = _isoGroupOrZero(match, 4);
    final minute = _isoGroupOrZero(match, 5);
    final second = _isoGroupOrZero(match, 6);
    // A timezone marker with no time part is malformed, not a valid date.
    if (match.group(7) != null && match.group(4) == null) return false;
    final offsetHour = _isoGroupOrZero(match, 9);
    final offsetMinute = _isoGroupOrZero(match, 10);
    if (month < 1 || month > 12) return false;
    if (day < 1 || day > DateTime(year, month + 1, 0).day) return false;
    if (hour > 23 || minute > 59 || second > 59) return false;
    if (offsetHour > 23 || offsetMinute > 59) return false;
    return true;
  }
  // Not a shape this matcher models: fail closed instead of letting
  // DateTime.tryParse normalize an out-of-range component (#1560).
  return false;
}
