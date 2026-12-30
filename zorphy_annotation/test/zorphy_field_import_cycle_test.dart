// Regression for issue #1578 — break the 2-file circular import SCC in
// zorphy_annotation.
//
// Before the fix, `zorphy_field.dart` imported `zorphy_query_predicates.dart`
// (for the predicate builder methods and the comparison/string extensions in
// `zorphy_field/extensions_and_index.dart`) while that library imported
// `zorphy_field.dart` (for the `ZorphyField` type) — a 2-node SCC. The fix
// moves every predicate builder into `zorphy_query_predicates.dart` as
// extensions and drops the reverse import, so the monorepo must report zero
// strongly-connected components across all three packages.
//
// The second test pins the other acceptance criterion: the public API of
// `package:zorphy_annotation/zorphy_annotation.dart` stays source-compatible
// — every builder that used to be an instance method (or a part extension) is
// still callable through the barrel after the move to extensions.
library;

import 'dart:io';
import 'dart:math';

import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:test/test.dart';

/// Minimal runtime entity for the compat assertions.
final class Widget {
  const Widget(this.id, this.price, this.name, [this.note]);

  final String id;
  final double price;
  final String name;
  final String? note;

  Widget copyWith({String? id, double? price, String? name, Object? note = _unset}) =>
      Widget(
        id ?? this.id,
        price ?? this.price,
        name ?? this.name,
        identical(note, _unset) ? this.note : note as String?,
      );

  static String _id(Widget w) => w.id;
  static Widget _setId(Widget w, String v) => w.copyWith(id: v);
  static double _price(Widget w) => w.price;
  static Widget _setPrice(Widget w, double v) => w.copyWith(price: v);
  static String _name(Widget w) => w.name;
  static Widget _setName(Widget w, String v) => w.copyWith(name: v);
  static String? _note(Widget w) => w.note;
  static Widget _setNote(Widget w, String? v) => w.copyWith(note: v);
}

const _unset = Object();

/// A runtime descriptor with accessors, built the way the generator emits it
/// (mirrors `zorphy_field_test.dart`'s `ProductFields`).
const WidgetFields = _WidgetFields();

class _WidgetFields {
  const _WidgetFields();

  ZorphyField<Widget, String> get id => ZorphyField<Widget, String>(
    name: 'id',
    jsonKey: 'id',
    pointer: '/id',
    get: Widget._id,
    set: Widget._setId,
  );

  ZorphyField<Widget, double> get price => ZorphyField<Widget, double>(
    name: 'price',
    jsonKey: 'price',
    pointer: '/price',
    get: Widget._price,
    set: Widget._setPrice,
  );

  ZorphyField<Widget, String> get name => ZorphyField<Widget, String>(
    name: 'name',
    jsonKey: 'name',
    pointer: '/name',
    get: Widget._name,
    set: Widget._setName,
  );

  ZorphyField<Widget, String?> get note => ZorphyField<Widget, String?>(
    name: 'note',
    jsonKey: 'note',
    pointer: '/note',
    get: Widget._note,
    set: Widget._setNote,
  );
}

/// Tarjan strongly-connected components over the monorepo's three packages'
/// library import/export graph.
///
/// Nodes are absolute `lib/` file paths. Edges come from `import` and
/// `export` directives: `package:<pkg>/<rel>` resolves to `<pkg>/lib/<rel>`
/// for the three first-party packages (other packages are external and
/// skipped), relative specifiers resolve against the importing file (with or
/// without a `.dart` suffix). A cycle is any SCC with more than one member or
/// a self-edge.
class _CycleFinder {
  static const _packages = <String>[
    'zorphy_annotation',
    'zorphy',
    'zorphy_migrator',
  ];

  static Directory findRepoRoot() {
    var dir = Directory.current;
    while (true) {
      final found = _packages.every(
        (p) => File('${dir.path}/$p/pubspec.yaml').existsSync(),
      );
      if (found) return dir;
      final parent = dir.parent;
      if (parent.path == dir.path) {
        throw StateError(
          'could not locate the monorepo root above ${Directory.current.path}',
        );
      }
      dir = parent;
    }
  }

  static Map<String, Set<String>> buildGraph(Directory root) {
    final edges = <String, Set<String>>{};
    for (final pkg in _packages) {
      final libDir = Directory('${root.path}/$pkg/lib');
      if (!libDir.existsSync()) continue;
      final files = <File>[];
      void walk(Directory d) {
        for (final e in d.listSync()) {
          if (e is Directory) {
            walk(e);
          } else if (e is File && e.path.endsWith('.dart')) {
            files.add(e);
          }
        }
      }

      walk(libDir);
      for (final file in files) {
        if (_isPart(file)) continue; // a `part of` file is not a root library
        final from = _norm(file.path);
        final targets = <String>{};
        for (final spec in _specs(file)) {
          final resolved = _resolve(spec, from, root);
          if (resolved != null) targets.add(resolved);
        }
        edges.putIfAbsent(from, () => <String>{}).addAll(targets);
      }
    }
    return edges;
  }

  static final _specRe = RegExp(
    "^\\s*(import|export)\\s+['\"]([^'\"]+)['\"]",
    multiLine: true,
  );

  static Iterable<String> _specs(File file) => _specRe
      .allMatches(file.readAsStringSync())
      .map((m) => m.group(2)!);

  static String _norm(String p) => p.replaceAll(r'\', '/');

  /// A file with a top-level `part of` directive is a part, not a root
  /// library — it has no imports of its own and must not be a graph node.
  static bool _isPart(File file) {
    final head = file.readAsStringSync().split('\n').take(60).join('\n');
    return RegExp(r'^\s*part of\b', multiLine: true).hasMatch(head);
  }

  static String? _resolve(String spec, String from, Directory root) {
    if (spec.startsWith('package:')) {
      final rest = spec.substring('package:'.length);
      final slash = rest.indexOf('/');
      if (slash < 0) return null;
      final pkg = rest.substring(0, slash);
      final rel = rest.substring(slash + 1);
      if (!_packages.contains(pkg)) return null; // external (meta, test, ...)
      final candidate = _norm('${root.path}/$pkg/lib/$rel');
      return File(candidate).existsSync() ? candidate : null;
    }
    if (spec.startsWith('dart:')) return null;
    final base = from.substring(0, from.lastIndexOf('/') + 1);
    final candidate = _norm('$base$spec');
    if (File(candidate).existsSync()) return candidate;
    final withDart = _norm('$candidate.dart');
    return File(withDart).existsSync() ? withDart : null;
  }

  /// Returns every cyclic SCC as a list of file paths (each SCC with size > 1
  /// or a self-edge).
  static List<List<String>> findCycles(Directory root) {
    final graph = buildGraph(root);
    final index = <String, int>{};
    final lowlink = <String, int>{};
    final onStack = <String>{};
    final stack = <String>[];
    var counter = 0;
    final cycles = <List<String>>[];

    void strongConnect(String v) {
      index[v] = counter;
      lowlink[v] = counter;
      counter++;
      stack.add(v);
      onStack.add(v);
      for (final w in graph[v] ?? <String>{}) {
        if (!index.containsKey(w)) {
          strongConnect(w);
          lowlink[v] = min(lowlink[v]!, lowlink[w]!);
        } else if (onStack.contains(w)) {
          lowlink[v] = min(lowlink[v]!, index[w]!);
        }
      }
      if (lowlink[v]! == index[v]!) {
        final component = <String>[];
        String? w;
        do {
          w = stack.removeLast();
          onStack.remove(w);
          component.add(w);
        } while (w != v);
        final selfLoop = component.length == 1 &&
            (graph[component.single] ?? <String>{}).contains(component.single);
        if (component.length > 1 || selfLoop) cycles.add(component);
      }
    }

    for (final v in graph.keys) {
      if (!index.containsKey(v)) strongConnect(v);
    }
    return cycles;
  }
}

void main() {
  test(
    'no import cycles across zorphy_annotation / zorphy / zorphy_migrator '
    '(issue #1578: SCC count drops 1 -> 0)',
    () {
      final root = _CycleFinder.findRepoRoot();
      final cycles = _CycleFinder.findCycles(root);
      expect(
        cycles,
        isEmpty,
        reason: cycles.isEmpty
            ? 'no cycles'
            : 'import cycle(s) found:\n${cycles.map((c) => c.join('\n  ')).join('\n---\n')}',
      );
    },
  );

  test(
    'ZorphyField predicate builders stay source-compatible through the barrel '
    '(issue #1578 acceptance: 100% source-compatible exports)',
    () {
      final f = WidgetFields.price;
      final w = const Widget('a', 100, 'widget', 'note');

      // The nine builders that lived on the ZorphyField class body.
      expect(f.equals(100).matches(w), isTrue);
      expect(f.notEquals(100).matches(w), isFalse);
      expect(f.isIn([1, 2, 100]).matches(w), isTrue);
      expect(f.oneOf({200, 100}).matches(w), isTrue);
      expect(f.isNull().matches(const Widget('a', 0, 'x')), isFalse);
      expect(f.isNotNull().matches(w), isTrue);
      expect(f.asc(), isA<ZorphySort<Widget>>());
      expect(f.desc(), isA<ZorphySort<Widget>>());
      expect(f.nested(f.equals(100)), isA<ZorphyFilter<Widget>>());
      expect(f.inRange(50, 150).matches(w), isTrue);

      // The comparison/string/bool extensions moved from the part file.
      final name = WidgetFields.name;
      expect(name.lessThan('z').matches(w), isTrue);
      expect(name.greaterThanOrEqual('widget').matches(w), isTrue);
      expect(name.contains('dget').matches(w), isTrue);
      expect(name.startsWith('wid').matches(w), isTrue);
      expect(name.lessOrEqual('widget').matches(w), isTrue);
      expect(name.greaterOrEqual('widget').matches(w), isTrue);
      final note = WidgetFields.note;
      expect(note.lessThan('z').matches(w), isTrue); // nullable Comparable
      expect(note.isNull().matches(const Widget('a', 1, 'x', null)), isTrue);
      final boolLike = ZorphyField<Widget, bool>(
        name: 'flag',
        jsonKey: 'flag',
        pointer: '/flag',
        get: (w) => w.price > 0,
        set: (w, v) => w,
      );
      expect(boolLike.only(true).matches(w), isTrue);
    },
  );
}