// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/variant_factories.dart:
// `$`-prefixed type names inside generic arguments of @ZorphyUnion redirecting
// factories are lowered (issue #1275).

@Timeout(Duration(minutes: 6))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

const _source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'doc_link.zorphy.dart';

@ZorphyUnion()
abstract class $DocumentLink {
  const factory $DocumentLink.followUp({
    required List<$SlotBinding> slots,
  }) = $FollowUpLink;
}

@ZorphyValue()
abstract class $SlotBinding {
  String get slotId;
}

@ZorphyValue()
class $FollowUpLink implements $DocumentLink {
  final List<$SlotBinding> slots;
  const $FollowUpLink({required this.slots});
}
''';

void main() {
  test(r'factory $DocumentLink.followUp({List<$SlotBinding> slots}) emits '
      'valid List<SlotBinding>', () async {
    final root = Directory('test/.issue1275_variant_tmp').absolute;
    root.createSync(recursive: true);
    final fixture = root.createTempSync('doc_link_').absolute;
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    File('${fixture.path}/doc_link.dart').writeAsStringSync(_source);

    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    final path = '${fixture.path}/doc_link.dart';
    final resolved =
        await collection
                .contextFor(path)
                .currentSession
                .getResolvedLibrary(path)
            as ResolvedLibraryResult;
    final ir = HierarchyResolver.resolveLibrary(resolved.element);
    final emitted = const ArchetypeComposer().compose(ir);
    await collection.dispose();

    expect(emitted, isNot(contains(r'List<$SlotBinding>')));
    expect(emitted, contains('factory DocumentLink.followUp('));
    expect(emitted, contains('List<SlotBinding> slots'));
    expect(emitted, contains('FollowUpLink.fromTrusted(slots: slots)'));
  });
}
