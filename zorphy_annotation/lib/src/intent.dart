/// Canonical intent digest for `@ZorphyIntent` hierarchies (ISSUE-014, #189).
///
/// An intent is replayed across a trust boundary, so its identity must be a
/// pure function of its MEANING: the intent name plus its canonical field
/// values, and nothing else. Two nodes that carry the same intent name and the
/// same field values produce the same digest on every host, in every process,
/// on every run — that is what makes a replay verifiably a replay.
///
/// The canonical form is deliberately narrow:
///
/// * object keys are sorted alphabetically (byte-wise on their UTF-8 form), so
///   map iteration order cannot leak into the digest;
/// * no insignificant whitespace, and no separators that are not structural;
/// * strings are JSON-escaped, numbers keep their shortest round-trip form,
///   and `true`/`false`/`null` are their JSON literals.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'archetype_bases.dart';

/// The canonical-JSON + SHA-256 digest of one intent payload.
///
/// Generated `intentDigest()` methods call [compute] with their own
/// [intentName] and the intent's field values, so every leaf of a hierarchy
/// gets a digest over its OWN name — a `DeleteProductIntent` and an
/// `InspectProductIntent` carrying identical `productId` values never collide.
abstract final class ZorphyIntentDigest {
  /// The digest of [intentName] together with [fields].
  ///
  /// [fields] is the intent's payload as a name -> value map; nested maps and
  /// lists are canonicalized the same way, so a nested identity cannot depend
  /// on iteration order either.
  ///
  /// [maxDepth] caps container nesting and defaults to [zorphyWireMaxDepth].
  static String compute(
    String intentName,
    Map<String, Object?> fields, {
    int maxDepth = zorphyWireMaxDepth,
  }) => sha256
      .convert(
        utf8.encode(canonicalJson(intentName, fields, maxDepth: maxDepth)),
      )
      .toString();

  /// The canonical JSON payload the digest is taken over.
  ///
  /// Exposed because a replay can be diagnosed far more cheaply by diffing
  /// two payloads than by comparing two opaque hashes: the digest tells you
  /// THAT two intents differ, this tells you WHERE.
  ///
  /// [maxDepth] caps container nesting and defaults to [zorphyWireMaxDepth].
  static String canonicalJson(
    String intentName,
    Map<String, Object?> fields, {
    int maxDepth = zorphyWireMaxDepth,
  }) => _canonicalJson({
    'intentName': intentName,
    'fields': fields,
  }, maxDepth: maxDepth);

  /// Canonicalizes [value] with alphabetically sorted object keys.
  ///
  /// [depth] counts the containers between the root and [value]. A container
  /// deeper than [maxDepth], or one already on the active path [active] (a
  /// cycle), raises [ArgumentError]: a hostile or accidental graph must fail
  /// deterministically, never exhaust the stack.
  static String _canonicalJson(
    Object? value, {
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
    Set<Object>? active,
  }) {
    if (value == null) return 'null';
    if (value is String) return jsonEncode(value);
    if (value is bool) return value ? 'true' : 'false';
    if (value is num) {
      if (value is double && !value.isFinite) {
        throw ArgumentError.value(
          value,
          'value',
          'an intent field must be finite to have a canonical form',
        );
      }
      return value is int
          ? value.toString()
          : _canonicalDouble(value as double);
    }
    if (value is Map) {
      final path = active ?? Set<Object>.identity();
      _enter(value, depth, maxDepth, path);
      try {
        final keys = <String>[];
        for (final key in value.keys) {
          if (key is! String) {
            throw ArgumentError.value(
              key,
              'value',
              'an intent field map key must be a String, got ${key.runtimeType}',
            );
          }
          keys.add(key);
        }
        _sortKeysByUtf8(keys);
        return '{${keys.map((k) => '${jsonEncode(k)}:${_canonicalJson(value[k], depth: depth + 1, maxDepth: maxDepth, active: path)}').join(',')}}';
      } finally {
        path.remove(value);
      }
    }
    if (value is List) {
      final path = active ?? Set<Object>.identity();
      _enter(value, depth, maxDepth, path);
      try {
        return '[${value.map((item) => _canonicalJson(item, depth: depth + 1, maxDepth: maxDepth, active: path)).join(',')}]';
      } finally {
        path.remove(value);
      }
    }
    throw ArgumentError.value(
      value,
      'value',
      'an intent field must be JSON-encodable (null, bool, num, String, '
          'Map<String, Object?>, or a List of those)',
    );
  }

  /// Opens [container] on the active path, or explains why it may not open.
  ///
  /// The depth check comes first (it is the cheaper, and a too-deep graph is
  /// reported as such even when a cycle sits deeper); [path] is an
  /// identity-keyed set, so two distinct containers with equal contents are
  /// never mistaken for one another.
  static void _enter(
    Object container,
    int depth,
    int maxDepth,
    Set<Object> path,
  ) {
    if (depth > maxDepth) {
      throw ArgumentError.value(
        container,
        'value',
        'an intent field nests deeper than maxDepth ($maxDepth)',
      );
    }
    if (!path.add(container)) {
      throw ArgumentError.value(
        container,
        'value',
        'an intent field is a cyclic container: it contains itself',
      );
    }
  }

  /// Sorts [keys] by their UTF-8 byte sequence — the documented canonical
  /// order — instead of UTF-16 code units.
  ///
  /// The two orders invert for keys mixing supplementary-plane code points
  /// (`U+10000+`, whose UTF-16 form starts with a surrogate in 0xD800..0xDBFF)
  /// with BMP code points `U+E000..U+FFFF`; sorting by bytes keeps the digest
  /// identical across runtimes (issue #1446).
  static void _sortKeysByUtf8(List<String> keys) {
    keys.sort((a, b) {
      final ab = utf8.encode(a);
      final bb = utf8.encode(b);
      final shared = ab.length < bb.length ? ab.length : bb.length;
      for (var i = 0; i < shared; i++) {
        if (ab[i] != bb[i]) return ab[i] < bb[i] ? -1 : 1;
      }
      return ab.length == bb.length ? 0 : (ab.length < bb.length ? -1 : 1);
    });
  }

  /// Shortest round-trip form of a finite double, with the `.0` of a
  /// whole-number double kept.
  ///
  /// `double.toString()` is the shortest string that round-trips to the same
  /// double, and it keeps `2.0` as `2.0` — which is what stops the int `2`
  /// and the double `2.0` from canonicalizing to the same bytes (the test
  /// `an int and a double never canonicalize to the same bytes` is the guard).
  /// It is NOT true that `toString()` never uses exponent notation
  /// (`1e21.toString()` is `1e+21`); that does not break the contract, because
  /// the representation is deterministic across hosts, processes and runs.
  ///
  /// `-0.0` is folded onto `0.0` first (#1197): the two are numerically the
  /// same double (`-0.0 == 0.0`), so they must carry one digest, while the int
  /// `0` still prints `0` without a decimal point and stays distinct.
  static String _canonicalDouble(double value) {
    final text = (value == 0.0 ? 0.0 : value).toString();
    return text;
  }
}
