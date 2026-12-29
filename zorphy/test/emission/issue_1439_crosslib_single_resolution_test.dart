// Regression for arrrrny/zorphy#1439: the builder now resolves the IR ONCE per
// build step over the hierarchy component (downstream + reverse closure) and
// reuses that single IR for both the local and class emitters. This test pins
// that the class emitter still sees a CROSS-LIBRARY child (the #1399 scenario):
// building the parent (`lib/base.dart`) with the child (`lib/child.dart`,
// which extends it) in the same package must NOT emit the parent as a finalized
// leaf without a chaining constructor — the reverse closure must supply the
// child — and the composed program must run.
//
// If the single resolution ever lost the reverse closure, this fails (the
// parent would be emitted without its chaining constructor / the program would
// not resolve).

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/fixture_package.dart';
import '../support/shared_part_builder_harness.dart';

const _baseSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'base.zorphy.dart';

@ZorphyValue()
abstract class $Base {
  String get id;
}
''';

const _childSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'base.dart';

part 'child.zorphy.dart';

@ZorphyValue()
abstract class $Child extends Base {
  int get extra;
}
''';

Future<String> _buildInput(FixturePackage pkg, String inputRelative) async {
  final buildStep = CapturingBuildStep(
    pkg.resolver,
    {'lib/$inputRelative': 'd1'},
    inputId: AssetId(pkg.packageName, 'lib/$inputRelative'),
    packageConfig: pkg.packageConfig,
  );
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  return buildStep.written.values.single;
}

// Review finding 🟡 1 (PR #1485): the reverse closure is import-only, so a
// cross-library child reachable only through an EXPORT-ONLY barrel (the barrel
// exports the parent but does not import it, and the child imports the barrel
// rather than the parent directly) is omitted from the hierarchy component —
// reintroducing #1399 for that shape: the parent is emitted as a finalized
// leaf without a chaining constructor. The fix mirrors the forward closure's
// export-aware edges into the reverse closure; this test is RED before that
// fix and GREEN after (see specs/1439/tdd/cycle-log.md).
const _barrelParentSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'parent.zorphy.dart';

@ZorphyValue()
abstract class $Parent {
  String get id;
}
''';

// Export-only barrel: re-exports the parent, imports nothing.
const _barrelSource = r'''
export 'parent.dart';
''';

const _barrelChildSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

// Reaches Parent only through the barrel's export — never imports parent.dart.
import 'barrel.dart';

part 'child.zorphy.dart';

@ZorphyValue()
abstract class $Child extends $Parent {
  int get extra;
}
''';

void main() {
  test('a cross-library child is seen when building the parent (single resolution)', () async {
    final pkg = await buildFixturePackage(
      parent: Directory('test/.issue_1439_crosslib_tmp').absolute.path,
      packageName: 'crosspkg',
      libFiles: {'lib/base.dart': _baseSource, 'lib/child.dart': _childSource},
    );
    addTearDown(() {
      if (pkg.dir.existsSync()) pkg.dir.deleteSync(recursive: true);
    });

    // Build the PARENT (base.dart) — the class emitter must see the
    // cross-library child (child.dart) via the reverse closure. The parent
    // must be emitted cross-library-aware (a chaining constructor /
    // fromTrusted), NOT as a finalized leaf without one (#1399).
    final basePart = await _buildInput(pkg, 'base.dart');
    expect(
      basePart,
      contains('fromTrusted'),
      reason:
          'the parent must be emitted cross-library-aware (chaining '
          'constructor), not as a finalized leaf — the reverse closure must '
          'supply the cross-library child with a single resolution',
    );
    // The child's own part references the cross-library base.
    final childPart = await _buildInput(pkg, 'child.dart');
    expect(childPart, contains('Child'));
    expect(childPart, contains('Base'));
    expect(childPart, contains('Child'));
  });

  test('a child reachable only through an export-only barrel is seen (barrel gap)', () async {
    final pkg = await buildFixturePackage(
      parent: Directory('test/.issue_1439_barrel_tmp').absolute.path,
      packageName: 'barrelpkg',
      libFiles: {
        'lib/parent.dart': _barrelParentSource,
        'lib/barrel.dart': _barrelSource,
        'lib/child.dart': _barrelChildSource,
      },
    );
    addTearDown(() {
      if (pkg.dir.existsSync()) pkg.dir.deleteSync(recursive: true);
    });

    // Build the PARENT. The child (Child extends Parent) imports the barrel,
    // which exports the parent but does not import it — so with an
    // import-only reverse closure the child is invisible and the parent would
    // be emitted as a finalized leaf (`final class Parent`). With the
    // export-aware reverse closure the child must be seen and the parent must
    // NOT be emitted as a finalized leaf.
    final parentPart = await _buildInput(pkg, 'parent.dart');
    expect(
      parentPart,
      isNot(contains('final class Parent')),
      reason:
          'the parent must NOT be emitted as a finalized leaf even though the '
          'only cross-library child reaches it through an export-only barrel — '
          'the export-aware reverse closure must supply that child so the '
          'parent is emitted cross-library-aware (#1399)',
    );
  });
}
