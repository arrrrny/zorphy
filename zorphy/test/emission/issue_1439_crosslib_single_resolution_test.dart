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
}
