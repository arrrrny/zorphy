// Issue #1506 — acceptance follow-up for PR #1486 (NOT-DONE sub-items of #1452).
//
// Items 1, 3, 4 are implemented here (red-then-green); items 2, 5, 6 are
// re-recorded/pinned: a pin locks the current verified behavior so the audit
// gap cannot drift silently. Each test names its sub-item.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<(PolymorphicIr, String)> _compose(Map<String, String> sources) async {
  final root = Directory('test/.issue1506_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final parent = fixture.parent;
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final composed = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return (ir, composed);
}

Future<(PolymorphicIr, String)> _composeSource(String source) =>
    _compose({'nodes.dart': source});

String tight(String out) => out
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(',)', ')')
    .replaceAll(',]', ']')
    .replaceAll(',}', '}');

/// The text of the getter/method named [name] up to its terminating ';'.
String _memberBody(String out, String name) {
  final start = out.indexOf(name);
  if (start < 0) return '';
  final semi = out.indexOf(';', start);
  return out.substring(start, semi < 0 ? out.length : semi + 1);
}

void main() {
  group('#1506 item 1 — _rewriteVariants on computed getter bodies', () {
    test('a leaf computed getter referencing a variant is rewritten in the output', () async {
      final (_, out) = await _composeSource(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class \$Shape {
  double get area;
}

@ZorphyValue()
class \$Circle implements \$Shape {
  final double r;
  const \$Circle(this.r);
  @override
  double get area => 3.14 * r * r;
  \$Shape get scaled => \$Circle(r * 2);
}
''',
      );
      // The getter body must be token-aware variant-lowered like a constructor
      // default: `$Circle(r * 2)` -> `Circle(r * 2)`, and no `$`-variant survives
      // in the body (the generated class does not declare `$Circle`).
      final body = _memberBody(out, 'scaled');
      expect(body, contains('Circle(r * 2)'));
      expect(body, isNot(contains(r'$')));
      expect(out, isNot(contains(r'$Circle')));
    });

    test('an unrelated local \$ binding and its interpolated reference are '
        'preserved verbatim', () async {
      final (_, out) = await _composeSource(
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
class $Label {
  final int n;
  const $Label(this.n);
  String get label {
    final $value = 1;
    return 'v=${$value}';
  }
}
''',
      );
      expect(out, contains(r'$value = 1'));
      expect(out, contains(r'${$value}'));
    });
  });

  group('#1506 item 3 — _ParamShape.of generic comparison', () {
    test('an INVALID generic redirect List<String> -> List<int> is NOT emitted '
        '(legal redirecting-factory fixture; target reaches IR)', () async {
      final (ir, out) = await _composeSource(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$BadBox {
  final List<int> items;
  const \$BadBox(this.items);
  factory \$BadBox.str(List<String> items) = \$BadBox;
}
''',
      );
      final alias = ir
          .nodeFor(r'$BadBox')!
          .namedConstructors
          .singleWhere((c) => c.name == 'str');
      expect(
        alias.redirectTarget,
        r'$BadBox',
        reason: 'the redirecting-factory target reaches the IR',
      );
      // Soundness: String is not a subtype of int, so the redirect must stay
      // un-emitted. A wrongly-accepted redirect would emit uncompilable code.
      expect(out, isNot(contains('BadBox.str')));
    });

    test('a VALID generic factory redirect List<int> -> List<num> is carried '
        'to IR and emitted', () async {
      final (ir, out) = await _composeSource(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$NumBox {
  final List<num> items;
  const \$NumBox(this.items);
  factory \$NumBox.int(List<int> items) = \$NumBox;
}
''',
      );
      final alias = ir
          .nodeFor(r'$NumBox')!
          .namedConstructors
          .singleWhere((c) => c.name == 'int');
      expect(
        alias.redirectTarget,
        r'$NumBox',
        reason: 'the redirecting-factory target reaches the IR',
      );
      expect(
        out,
        contains('NumBox.int('),
        reason:
            'List<int> is assignable to List<num> (covariant), so the '
            'mirrored redirect is emitted',
      );
    });
  });

  group('#1506 item 4 — field-formal annotations on field-formal parameters', () {
    test('annotations on a field-formal parameter reach the field IR', () async {
      final (ir, _) = await _composeSource(
        '$_annotationImport'
        "import 'package:json_annotation/json_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$Cred {
  final String password;
  final bool isAdmin;
  final String nick;
  final String tag;
  \$Cred({
    @ZorphyField(ignore: true) required this.password,
    @ZorphyDomainBool() required this.isAdmin,
    @JsonKey(name: 'nick_name') required this.nick,
    @ZorphyMock(preset: 'fixed') required this.tag,
  });
}
''',
      );
      final fields = <String, ZorphyFieldIr>{
        for (final f in ir.nodeFor(r'$Cred')!.fields) f.name: f,
      };
      // A field-formal parameter's annotations must reach the field IR exactly
      // as they do for a declared field (the #1506 fix): ignore, domain-bool,
      // @JsonKey wire name, and @ZorphyMock hint.
      expect(fields['password']!.isIgnored, isTrue);
      expect(fields['isAdmin']!.isDomainBool, isTrue);
      expect(fields['nick']!.wireName, 'nick_name');
      expect(fields['tag']!.mockHint, isNotNull);
    });

    test('field-formal annotations survive an unannotated constructor in '
        'either declaration order', () async {
      final (ir, _) = await _composeSource(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$Before {
  final String password;
  \$Before({@ZorphyRedacted() required this.password});
  \$Before.other(this.password);
}

@ZorphyValue()
class \$After {
  final String password;
  \$After(this.password);
  \$After.other({@ZorphyRedacted() required this.password});
}
''',
      );
      expect(
        ir
            .nodeFor(r'$Before')!
            .fields
            .singleWhere((f) => f.name == 'password')
            .isRedacted,
        isTrue,
        reason: 'a later unannotated constructor must not erase redaction',
      );
      expect(
        ir
            .nodeFor(r'$After')!
            .fields
            .singleWhere((f) => f.name == 'password')
            .isRedacted,
        isTrue,
        reason: 'an earlier unannotated constructor must not hide redaction',
      );
    });
  });

  group('#1506 item 5 — constructor default priority (unnamed-first), pinned', () {
    test(
      'the unnamed const constructor carries the spec defaults and fromTrusted '
      'mirrors them (no drift)',
      () async {
        final (_, out) = await _composeSource(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$NetCfg {
  final String host;
  final int port;
  final Duration timeout;
  const \$NetCfg.named({
    this.host = 'competing',
    this.port = 1,
    this.timeout = const Duration(seconds: 1),
  });
  const \$NetCfg({
    this.host = 'localhost',
    this.port = 8080,
    this.timeout = const Duration(seconds: 30),
  });
}
''',
        );
        final t = tight(out);
        // The unnamed const constructor is emitted (unnamed-first) with the
        // declared defaults intact, even though a named constructor declaring
        // competing defaults appears earlier in the source.
        expect(t, contains('constNetCfg({'));
        expect(t, contains("host='localhost'"));
        expect(t, contains('port=8080'));
        expect(t, contains('constDuration(seconds:30)'));
        // fromTrusted (the snapshotting seam) carries the SAME unnamed defaults
        // — no drift between the unnamed seam and the trusted seam, and no
        // last/first-constructor bleed from the competing named defaults.
        final fromTrusted = _memberBody(out, 'NetCfg.fromTrusted');
        expect(tight(fromTrusted), contains("host='localhost'"));
        expect(tight(fromTrusted), contains('port=8080'));
        expect(tight(fromTrusted), isNot(contains('competing')));
      },
    );
  });

  group('#1506 item 2 — BigInt/matrix re-record: Duration/Uri/Uint8List/Set '
      'are encodable on the plain path', () {
    test('a value with Duration/Uri/Uint8List/Set/BigInt composes with no '
        'not-encodable rejection and emits every type', () async {
      final (ir, out) = await _composeSource(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$Mixed {
  final Duration d;
  final Uri u;
  final Uint8List b;
  final Set<int> s;
  final BigInt big;
}
''',
      );
      expect(
        ir.diagnostics.where(
          (d) => d.message.toLowerCase().contains('not encodable'),
        ),
        isEmpty,
        reason:
            'the plain entity path must not reject these as non-encodable '
            '(the #606 matrix/BigInt context is re-recorded, owner #606)',
      );
      for (final type in [
        'Duration',
        'Uri',
        'Uint8List',
        'Set<int>',
        'BigInt',
      ]) {
        expect(out, contains(type), reason: 'emitted codec must mention $type');
      }
    });
  });

  group('#1506 item 6 — unknownEnumValue re-export prefix: pinned decode', () {
    test('a prefixed-import unknownEnumValue decodes through the prefixed '
        'constant (via a barrel re-export)', () async {
      final (_, out) = await _compose({
        'enums.dart': 'enum Tier { low, high, unknown }\n',
        'barrel.dart': "export 'enums.dart';\n",
        'nodes.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'barrel.dart' as e;
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$Lev {
  @ZorphyField(unknownEnumValue: e.Tier.unknown)
  final e.Tier tier;
}
''',
      });
      expect(out, contains('unknownValue: e.Tier.unknown'));
      expect(out, contains('enumByName<e.Tier>'));
    });
  });
}
