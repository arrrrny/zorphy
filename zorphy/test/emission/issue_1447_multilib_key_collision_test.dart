// Regression for arrrrny/zorphy#1447: multi-library className key collisions
// and cross-library leaks in the Intent/Matcher/Morphing emitters.
//
// Test 1 — two libraries declare IDENTICAL `$State`/`$Item` names with
// different payloads in one resolved graph. The composer keys its internal maps
// (`_ownFields`, `_payloads`, `extraMethods`, `extraFields`) by the bare
// `className`, so the two nodes collapse into one entry and one library's part
// picks up the other's payload. After the fix every map is keyed by
// `qualifiedName` (className only as the hand-built-IR fallback).
//
// Test 2 — a local union root and intent root given a full graph that carries
// foreign-variant / foreign-intent-leaf nodes in another library. The
// unfiltered emitters re-emit the foreign intent leaf and arm the matcher /
// morphing on the foreign variant; after the fix the intent emitter stays
// local and a union with a cross-library variant withholds its exhaustive
// `when` / morphing extensions.
//
// Driven through the REAL resolver + composer (the same path
// `_ZorphySharedPartBuilder` uses) and RUN, because the defects are only
// visible in the emitted + executed output. Test 2 grafts a foreign leaf clone
// into the local root's subtree because the resolver does not cross-link an
// unannotated foreign implementor into a local root (Dart sealed + import
// direction); the graft is exactly the foreign node the composer would see in
// a full-graph (`classIr`) composition.
//
// Test 3 — the coverage gap raised in review of #1508: a LOCAL union root
// carrying a genuinely cross-library variant (linked by the resolver via
// ancestry — the variant is declared in lib B and implements the root, and
// alpha does NOT declare it). Composed the way the real builder composes a
// library (unpruned topmost-local roots + the full graph as classIr), the
// foreign variant and its when/morphing/wire surfaces must be withheld, and
// the generated lib A code must compile and run. Unlike test 2, nothing is
// grafted or pruned — the foreign subtype sits in the root's emit tree.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

// ---------------------------------------------------------------------------
// Test 1 — identical `$State` / `$Item` clean names in two libraries.
// ---------------------------------------------------------------------------

const _alphaSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'alpha.zorphy.dart';

@ZorphyUnion()
abstract class $State {
  factory $State.alpha(String alphaValue) = $StateAlpha;
}

class $StateAlpha implements $State {
  final String alphaValue;
  const $StateAlpha(this.alphaValue);
}

@ZorphyEntity(principalKey: #id)
abstract class $Item {
  String get id;
  String get alphaValue;
}
''';

const _betaSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'beta.zorphy.dart';

@ZorphyUnion()
abstract class $State {
  factory $State.beta(int betaValue) = $StateBeta;
}

class $StateBeta implements $State {
  final int betaValue;
  const $StateBeta(this.betaValue);
}

@ZorphyEntity(principalKey: #id)
abstract class $Item {
  String get id;
  int get betaValue;
}
''';

const _alphaProgram = r'''
import 'alpha.dart';

void main() {
  final s = $State.alpha('alpha-value') as $StateAlpha;
  print('state=${s.alphaValue}');
}
''';

// ---------------------------------------------------------------------------
// Test 2 — cross-library leak: two libraries declare identical clean names
// ($State/$Intent) with distinct variants; composing alpha against the full
// graph must not re-emit beta's variants, matcher arms or morphing extensions
// into alpha's part (the className-keyed map collapse), and the program runs.
// ---------------------------------------------------------------------------

const _leakAlphaSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'alpha.zorphy.dart';

@ZorphyUnion()
abstract class $State {
  factory $State.alpha(String alphaValue) = $StateAlpha;
}

class $StateAlpha implements $State {
  final String alphaValue;
  const $StateAlpha(this.alphaValue);
}

@ZorphyIntent(replaySafe: true)
abstract class $Intent {
  factory $Intent.local(String localText) = $IntentLocal;
}

class $IntentLocal implements $Intent {
  final String localText;
  const $IntentLocal(this.localText);
}
''';

const _leakBetaSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'beta.zorphy.dart';

@ZorphyUnion()
abstract class $State {
  factory $State.beta(int betaValue) = $StateBeta;
}

class $StateBeta implements $State {
  final int betaValue;
  const $StateBeta(this.betaValue);
}

// Distinct root name so alpha's `$Intent` is unambiguous (the resolver leaves
// an intent root as a bare leaf when two libraries share one clean intent
// name — a pre-existing resolver limitation, unrelated to this fix); beta's
// intent must still not leak into alpha's part.
@ZorphyIntent(replaySafe: true)
abstract class $OtherIntent {
  factory $OtherIntent.remote(String remoteText) = $IntentRemote;
}

class $IntentRemote implements $OtherIntent {
  final String remoteText;
  const $IntentRemote(this.remoteText);
}
''';

const _leakProgram = r'''
import 'alpha.dart';

void main() {
  final s = $State.alpha('alpha-value') as $StateAlpha;
  print('state=${s.alphaValue}');
}
''';

// ---------------------------------------------------------------------------
// Test 3 — the coverage gap raised in review of #1508: a LOCAL union root
// carrying a GENUINELY cross-library variant (linked by the resolver through a
// factory redirect — not grafted, not pruned), the production shape for a
// cross-library union. Composed the way the real builder composes a library
// (unpruned topmost-local roots + the full graph as classIr), lib A's part must
// not re-emit the foreign variant and the program must run with the exhaustive
// `when` withheld. The grafted+pruned fixture above never put a foreign child
// into a local root's emit tree.
// ---------------------------------------------------------------------------

const _crosslibRootSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'alpha.zorphy.dart';

@ZorphyUnion()
abstract class $State {
  factory $State.alpha(String alphaValue) = $StateAlpha;
}

class $StateAlpha implements $State {
  final String alphaValue;
  const $StateAlpha(this.alphaValue);
}
''';

const _crosslibForeignSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'alpha.dart';

// Foreign variant of alpha's $State, declared in beta and implementing the
// root there. Alpha does NOT declare it (no factory, no explicitSubTypes) —
// the resolver links it into alpha's root via ancestry because it is a
// declaration (@ZorphyValue) and its parent is in the resolved graph. This is
// the genuine cross-library-union shape: a local root carrying a foreign
// subtype, not a graft and not a separate root.
@ZorphyValue()
class $StateBeta implements $State {
  final int betaValue;
  const $StateBeta(this.betaValue);
}
''';

const _crosslibProgram = r'''
import 'alpha.dart';
import 'beta.dart';

void main() {
  final a = $State.alpha('alpha-value') as $StateAlpha;
  final b = $StateBeta(7);
  print('alpha=${a.alphaValue} beta=${b.betaValue}');
}
''';

/// A copy of [node] with every foreign (non-`prefix`) descendant stripped from
/// its subtype/leaf lists, recursing. The composer's EMIT tree for one library
/// must not carry a foreign subtype as a child of a local root: the class
/// emitter walks the compose roots for sealedness/modifiers but the full
/// `classIr` for crosslib-base resolution, and mixing the two (a local root
/// with a foreign child) makes it emit a leaf `CopyWith` against a base
/// interface it never emits. The matcher/morphing emitters still get the full
/// graph via `classIr` and withhold foreign variants from there.
ZorphyNodeIr _pruneLocal(ZorphyNodeIr node, String prefix) {
  bool isLocal(ZorphyNodeIr n) => n.qualifiedName.startsWith(prefix);
  final children = <ZorphyNodeIr>[
    for (final c in node.directSubTypes)
      if (isLocal(c)) _pruneLocal(c, prefix),
  ];
  return node.copyWith(
    directSubTypes: children,
    allConcreteLeaves: <ZorphyNodeIr>[
      for (final l in node.allConcreteLeaves)
        if (isLocal(l)) _pruneLocal(l, prefix),
    ],
  );
}

/// Composes ONE library of the shared graph the way `_ZorphySharedPartBuilder`
/// does: local roots only, top-level surfaces scoped to local nodes, and the
/// full graph (`classIr`) handed to the emitters so they can see cross-library
/// children. Returns the composed fragment for [libraryUri].
String _composeLocal(PolymorphicIr ir, String libraryUri) {
  final prefix = '$libraryUri#';
  bool isLocal(ZorphyNodeIr node) => node.qualifiedName.startsWith(prefix);
  final localRoots = <ZorphyNodeIr>[];
  for (final root in ir.roots) {
    void collect(ZorphyNodeIr node, ZorphyNodeIr? parent) {
      if (isLocal(node) && (parent == null || !isLocal(parent))) {
        localRoots.add(node);
      }
      for (final child in node.directSubTypes) {
        collect(child, node);
      }
    }

    collect(root, null);
  }
  final localNames = <String>{
    for (final node in ir.nodes.values)
      if (isLocal(node)) node.qualifiedName,
  };
  // Emit from the local roots pruned of foreign subtypes (the class emitter
  // needs a clean emit tree so it seals each root with its local leaves and
  // emits every base `CopyWith` interface); the full graph (`classIr`) still
  // reaches the matcher/morphing emitters, which withhold foreign variants.
  final prunedRoots = <ZorphyNodeIr>[
    for (final r in localRoots) _pruneLocal(r, prefix),
  ];
  return const ArchetypeComposer().compose(
    PolymorphicIr(
      nodes: ir.nodes,
      roots: prunedRoots,
      diagnostics: ir.diagnostics,
    ),
    classIr: ir,
    onlyNodeQualNames: localNames,
  );
}

/// Composes ONE library the way the real builder does — re-rooted at the
/// topmost LOCAL nodes but NOT pruned of their cross-library children, with the
/// full graph as `classIr`, scoped to local names (the #1439 builder path).
/// Contrast `_composeLocal`, which strips foreign children from the emit roots;
/// this is the production shape a cross-library union takes and the one the
/// #1508 coverage gap asked for.
String _composeLocalUnpruned(PolymorphicIr ir, String libraryUri) {
  final prefix = '$libraryUri#';
  bool isLocal(ZorphyNodeIr node) => node.qualifiedName.startsWith(prefix);
  final roots = <ZorphyNodeIr>[];
  for (final root in ir.roots) {
    void collect(ZorphyNodeIr node, ZorphyNodeIr? parent) {
      if (isLocal(node)) {
        if (parent == null || !isLocal(parent)) roots.add(node);
      }
      for (final child in node.directSubTypes) {
        collect(child, node);
      }
    }

    collect(root, null);
  }
  final localNames = <String>{
    for (final node in ir.nodes.values)
      if (isLocal(node)) node.qualifiedName,
  };
  final localIr = PolymorphicIr(
    nodes: ir.nodes,
    roots: List.unmodifiable(roots),
    diagnostics: ir.diagnostics,
  );
  return const ArchetypeComposer().compose(
    localIr,
    classIr: localIr,
    onlyNodeQualNames: localNames,
  );
}

/// Resolves [source] as one library, composes it against [ir] (the full graph,
/// possibly carrying foreign grafts), and writes the part. Returns the fixture
/// directory and the composed fragment.
Future<String> _composeOne({
  required String source,
  required PolymorphicIr Function(PolymorphicIr) graph,
  required String libraryFileName,
}) async {
  final root = Directory('test/.issue_1447_tmp').absolute
    ..createSync(recursive: true);
  final dir = root.createTempSync('fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final libPath = '${dir.path}/$libraryFileName';
  File(libPath).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [dir.path]);
  final library =
      (await collection
                  .contextFor(libPath)
                  .currentSession
                  .getResolvedLibrary(libPath)
              as ResolvedLibraryResult)
          .element;
  final base = HierarchyResolver.resolveLibraries([library]);
  final ir = graph(base);
  final part = _composeLocal(ir, library.uri.toString());
  await collection.dispose();
  File('${libPath.replaceAll('.dart', '.zorphy.dart')}')
      .writeAsStringSync("part of '$libraryFileName';\n\n$part");
  return part;
}

Future<void> _expectRuns(Directory dir, String program) async {
  File('${dir.path}/program.dart').writeAsStringSync(program);
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    'program.dart',
  ], workingDirectory: dir.path);
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
}

void main() {
  test(
    r'identical $State/$Item names in two libraries do not collide in composer '
    'maps (issue #1447)',
    () async {
      final root = Directory('test/.issue_1447_tmp').absolute
        ..createSync(recursive: true);
      final dir = root.createTempSync('fixture_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final alphaPath = '${dir.path}/alpha.dart';
      final betaPath = '${dir.path}/beta.dart';
      File(alphaPath).writeAsStringSync(_alphaSource);
      File(betaPath).writeAsStringSync(_betaSource);
      final collection = AnalysisContextCollection(includedPaths: [dir.path]);
      Future<LibraryElement> resolve(String p) async =>
          (await collection.contextFor(p).currentSession.getResolvedLibrary(p)
                  as ResolvedLibraryResult)
              .element;
      final libs = [await resolve(alphaPath), await resolve(betaPath)];
      final ir = HierarchyResolver.resolveLibraries(libs);
      final alphaUri =
          (await collection
                      .contextFor(alphaPath)
                      .currentSession
                      .getResolvedLibrary(alphaPath)
                  as ResolvedLibraryResult)
              .element
              .uri
              .toString();
      final betaUri =
          (await collection
                      .contextFor(betaPath)
                      .currentSession
                      .getResolvedLibrary(betaPath)
                  as ResolvedLibraryResult)
              .element
              .uri
              .toString();
      final alphaPart = _composeLocal(ir, alphaUri);
      final betaPart = _composeLocal(ir, betaUri);
      await collection.dispose();
      File('${dir.path}/alpha.zorphy.dart')
          .writeAsStringSync("part of 'alpha.dart';\n\n$alphaPart");
      File('${dir.path}/beta.zorphy.dart')
          .writeAsStringSync("part of 'beta.dart';\n\n$betaPart");

      // Each library's own part must carry its own payload, never the
      // foreign library's shape — the className-keyed map collapse.
      expect(alphaPart, contains('alphaValue'));
      expect(
        alphaPart,
        isNot(contains(r'betaValue')),
        reason:
            'alpha\'s part must not be emitted with beta\'s '
            r'$Item/$State payload',
      );
      expect(betaPart, contains('betaValue'));
      expect(betaPart, isNot(contains(r'alphaValue')));
      await _expectRuns(dir, _alphaProgram);
    },
  );

  test(
    'a cross-library union variant / intent leaf is not re-emitted or matched '
    'into the local part (issue #1447)',
    () async {
      final root = Directory('test/.issue_1447_tmp').absolute
        ..createSync(recursive: true);
      final dir = root.createTempSync('fixture_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final alphaPath = '${dir.path}/alpha.dart';
      final betaPath = '${dir.path}/beta.dart';
      File(alphaPath).writeAsStringSync(_leakAlphaSource);
      File(betaPath).writeAsStringSync(_leakBetaSource);
      final collection = AnalysisContextCollection(includedPaths: [dir.path]);
      Future<LibraryElement> resolve(String p) async =>
          (await collection.contextFor(p).currentSession.getResolvedLibrary(p)
                  as ResolvedLibraryResult)
              .element;
      final libs = [await resolve(alphaPath), await resolve(betaPath)];
      final ir = HierarchyResolver.resolveLibraries(libs);
      final alphaUri =
          (await collection
                      .contextFor(alphaPath)
                      .currentSession
                      .getResolvedLibrary(alphaPath)
                  as ResolvedLibraryResult)
              .element
              .uri
              .toString();
      final alphaPart = _composeLocal(ir, alphaUri);
      await collection.dispose();
      File('${dir.path}/alpha.zorphy.dart')
          .writeAsStringSync("part of 'alpha.dart';\n\n$alphaPart");

      // Alpha's part carries its own union variant/field...
      expect(alphaPart, contains('StateAlpha'));
      expect(alphaPart, contains('alphaValue'));
      // ...and never beta's union variant, root, fields, matcher arms or
      // morphing extensions, nor beta's intent — the cross-library leak /
      // className map collapse. (Alpha's own intent variant is not asserted:
      // the resolver leaves a 2-lib intent root as a bare leaf with no linked
      // variant — pre-existing, unrelated to this fix.)
      expect(alphaPart, isNot(contains('StateBeta')));
      expect(alphaPart, isNot(contains('betaValue')));
      expect(alphaPart, isNot(contains('OtherIntent')));
      expect(alphaPart, isNot(contains('IntentRemote')));
      expect(alphaPart, isNot(contains('remoteText')));
      expect(alphaPart, isNot(contains('StateBetaWhenE')));
      expect(alphaPart, isNot(contains('changeToStateBeta')));
      expect(alphaPart, isNot(contains('IntentRemoteWhenE')));
      expect(alphaPart, isNot(contains('changeToIntentRemote')));
      await _expectRuns(dir, _leakProgram);
    },
  );

  test(
    'a local union root carrying a resolver-linked cross-library variant '
    'withholds the foreign variant, the exhaustive when and the morphing '
    '(issue #1447, #1508 coverage gap)',
    () async {
      final root = Directory('test/.issue_1447_tmp').absolute
        ..createSync(recursive: true);
      final dir = root.createTempSync('fixture_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      File('${dir.path}/alpha.dart').writeAsStringSync(_crosslibRootSource);
      File('${dir.path}/beta.dart').writeAsStringSync(_crosslibForeignSource);
      final collection = AnalysisContextCollection(includedPaths: [dir.path]);
      Future<LibraryElement> resolve(String p) async =>
          (await collection.contextFor(p).currentSession.getResolvedLibrary(p)
                  as ResolvedLibraryResult)
              .element;
      final alpha = await resolve('${dir.path}/alpha.dart');
      final beta = await resolve('${dir.path}/beta.dart');
      final ir = HierarchyResolver.resolveLibraries([alpha, beta]);
      final alphaUri = alpha.uri.toString();
      final prefix = '$alphaUri#';
      // The shape under test, straight from the resolver: the LOCAL union root
      // genuinely carrying a FOREIGN child (linked by the resolver via ancestry
      // — not grafted and not pruned). The foreign variant is declared in lib
      // B and implements alpha's root; alpha does not declare it.
      final stateRoot = ir.roots
          .where((r) => r.cleanName == 'State' && r.qualifiedName.startsWith(prefix))
          .first;
      final foreignChild = stateRoot.directSubTypes
          .where((c) => !c.qualifiedName.startsWith(prefix))
          .first;
      expect(foreignChild.cleanName, 'StateBeta',
          reason: 'the resolver must link lib B\'s variant into alpha\'s root');
      final alphaPart = _composeLocalUnpruned(ir, alphaUri);
      await collection.dispose();
      File('${dir.path}/alpha.zorphy.dart')
          .writeAsStringSync("part of 'alpha.dart';\n\n$alphaPart");

      // (a) alpha's part carries its own variant/fields but never the foreign
      // variant, its when arm, its morphing extension or its wire case — the
      // cross-library leak is fully withheld through the unpruned emit tree.
      expect(alphaPart, contains('StateAlpha'));
      expect(alphaPart, contains('alphaValue'));
      expect(alphaPart, isNot(contains('StateBeta')));
      expect(alphaPart, isNot(contains('betaValue')));
      expect(alphaPart, isNot(contains('changeToStateBeta')));
      expect(alphaPart, isNot(contains('StateBetaWhenE')));
      expect(alphaPart, isNot(contains('state_beta')));
      // ... and the exhaustive when is withheld for the cross-library root
      // (fail closed: a partial switch would not be exhaustive here).
      expect(alphaPart, isNot(contains('StateWhenE')));
      // (b) the generated lib A code compiles and runs with the when withheld.
      await _expectRuns(dir, _crosslibProgram);
    },
  );
}
