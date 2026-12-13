/// Emits `<Name>MockData` trusted seed builders (ISSUE-015, #190) and
/// `<Name>WireFixtures` boundary test fixtures (ISSUE-016, #191).
///
/// A mock-first consumer seeds a `ZfaStore` backend, a golden fixture, or a
/// screenshot harness from generated data instead of hand-writing it. This
/// emitter produces that data as a `<Name>MockData` class per node, built
/// entirely from `package:code_builder` specs and formatted by
/// [ZorphyEmitter] — no preset, no `generate*` toggle, per the issue's §5 gate.
///
/// It also emits `<Name>WireFixtures` for `@ZorphyEntity` and `@ZorphyIntent`,
/// providing `validMap({int seed = 0})` and `corruptMaps()`.
///
/// The emitted surface, straight from the issue's §2:
///
/// ```dart
/// class ProductMockData {
///   ProductMockData._();
///
///   static Product single({int seed = 0, int depth = 0}) {
///     if (depth > 8) throw UnsupportedError(…);
///     return Product.fromTrusted(
///       id: 'id-${seed}',
///       name: 'name@example.com',
///       price: 19.99,
///     );
///   }
///
///   static List<Product> list({int count = 10}) =>
///       List<Product>.generate(count, (index) => single(seed: index));
///
///   static ProductPatch samplePatch() {
///     var patch = ProductPatch();
///     patch = patch.withId('id-${0}');
///     patch = patch.withPrice(19.99);
///     return patch;
///   }
/// }
/// ```
///
/// and, for a polymorphic root with concrete leaves,
///
/// ```dart
/// class NotificationMockData {
///   NotificationMockData._();
///
///   static Notification single({int seed = 0, int depth = 0}) =>
///       switch (seed % 2) {
///         0 => OrderNotificationMockData.single(seed: seed, depth: depth),
///         1 => PriceDropNotificationMockData.single(seed: seed, depth: depth),
///         _ => throw StateError('seed outside the rotation'),
///       };
///
///   static List<Notification> list({int count = 10}) =>
///       List<Notification>.generate(count, (index) => single(seed: index));
/// }
/// ```
///
/// ## Determinism
///
/// Every seed value is a pure function of `(seed, field name, field type)`, so
/// the same seed yields the same value on every run and every machine — the
/// property a golden fixture needs. Nothing reads a clock or `Random`, and the
/// per-field offset is derived from the field NAME rather than a hash code
/// (which is not stable across processes).
///
/// The polymorphic rotation is `seed % leaves.length`, so `list(count: n)`
/// walks every registered subtype in declaration order and each element's
/// principal key (`<field>-<seed>`) is unique — §5's heterogeneity and
/// uniqueness criteria both fall out of it.
///
/// ## `@ZorphyMock` field hints
///
/// A field annotated `@ZorphyMock(preset: ...)` seeds from the reserved preset
/// table ([ZorphyMockPresets]); `@ZorphyMock(example: ...)` seeds from that
/// literal verbatim. A hint wins over the type-derived default.
///
/// The producer reads the annotations off its own class elements and hands them
/// in through [emit]'s `mockSeeds`, because the IR deliberately carries no
/// annotation data. A preset name outside the reserved set is a
/// consumer-defined seed this emitter cannot know, so it falls through to the
/// type default rather than emitting a literal it would have to invent. A
/// KNOWN preset or example that does not fit the field's declared type falls
/// through the same way: a `price` on an `int` field is not a licence to hand
/// a `double` to an `int` parameter.
///
/// ## Seedability — a type this emitter cannot seed is never fabricated
///
/// `single()` constructs through the node's own `fromTrusted`, whose
/// non-nullable parameters are `required`. So a field of a type outside the
/// seeder's surface — `Uint8List`, `Uri`, a type variable, a generic contract
/// (`$Box<int>`) — has no honest literal: the old catch-all handed every one of
/// them a `String`, and the emitted source then did not compile. The rule is
/// that the per-field seeder answers `null` for such a type, and the callers
/// decide:
///
/// - a NULLABLE field is simply omitted from the `fromTrusted` arguments (the
///   parameter is optional, and the value stays `null`);
/// - a non-nullable field makes the node's `single()` unseedable, so it throws
///   a documented `UnsupportedError` instead of emitting a call that cannot
///   compile;
/// - `samplePatch()` skips the field either way, since its fluent builder
///   carries something other than a raw seeded value.
///
/// A field typed as another `$`-declared contract is INSIDE the surface: it
/// seeds by recursion into that contract's own `<Clean>MockData.single(seed:)`
/// (#821), bare or as a `List`/`Set`/`Map` element, so a versioned aggregate
/// whose fields are value objects is seedable at all. The nested seed receives
/// the CALLER's seed, which keeps `single(seed:)` a pure function of it.
///
/// That recursion is BOUNDED, because a `$`-contract graph may be cyclic — a
/// `$Node { String id; $Node? parent; }` or a mutual `$A`/`$B` pair, a shape
/// [HierarchyResolver] explicitly supports. Every emitted `single()` takes an
/// internal `depth` and throws its documented `UnsupportedError` past
/// [_maxNestedSeedDepth], a nullable nested field or collection element seeds
/// through `maybeSingle` (which answers `null` at the cap instead of throwing),
/// and a REQUIRED nested field seeds through `single()` — so a cycle bottoms out
/// as the omission the pre-#821 emitter always produced instead of a
/// `StackOverflowError`.
///
/// A nested contract is seeded through its own `<Clean>MockData.single`, so a
/// nested node that cannot seed itself (a required `Uri`, a generic contract)
/// makes THIS node throw too — the omission rule applies to the nested node's
/// fields, not to the field that carries it. A nullable carrier and a collection
/// carrier do keep their omission: they go through `maybeSingle`, which turns
/// that refusal into a `null` (and, through the null-aware literal, into the
/// empty collection), so only a REQUIRED carrier propagates the refusal.
///
/// A node whose class name carries type parameters (`Box<T>`) is not emitted at
/// all, matching the generator's own posture for generic hierarchies
/// (`PatchGenerator.shouldGenerate` withholds a generic sealed root).
///
/// ## Output shape
///
/// The result is a PART-FILE BODY: class declarations with no `import`/`part`
/// directives, exactly like `IntentEmitter`'s output. The Owning library
/// supplies the imports the fragment names — at minimum the annotation library
/// for `@ZorphyMock`, and the entity's own library for the classes it
/// constructs and patches it builds.
library;

import 'package:code_builder/code_builder.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

import '../ast/type_ref.dart';
import '../parser/polymorphic_ir.dart';
import 'emission_name_helpers.dart';
import 'emitter.dart';
import 'wire_kind.dart';

part 'mock_fixture_emitter/class_spec.dart';
part 'mock_fixture_emitter/collection_seeds.dart';
part 'mock_fixture_emitter/type_fit.dart';
part 'mock_fixture_emitter/default_seeds.dart';
part 'mock_fixture_emitter/seed_helpers.dart';
part 'mock_fixture_emitter/fixture_helpers.dart';

final class MockFixtureEmitter {
  /// Emits `<Name>MockData` classes for the nodes of a resolved hierarchy.
  /// The field kinds this emitter's seed classifier branches handle.
  ///
  /// Exposed so the wire-capability matrix's drift gate can derive its
  /// expected kind set from the emitters instead of a duplicate literal.
  static Set<WireKind> get classifiedKinds => seedClassifiedKinds;

  /// The shared spec-emission pipeline, so page width and the formatter are
  /// owned in ONE place ([ZorphyEmitter]).
  final ZorphyEmitter _emitter;

  /// The CONCRETE class names of the nodes whose `<Name>MockData` this run
  /// emits, set by [emit]/[emitForNode] before any spec is built.
  ///
  /// A field typed as one of these (a union root's concrete sealed class, a
  /// leaf's class) seeds by recursion into its MockData exactly like a
  /// `$`-contract reference (zorphy#1073): the class is generated beside the
  /// `$` declaration and its MockData is emitted by the same call, so naming
  /// it always compiles.
  Set<String> _knownContracts = const {};

  /// Creates an emitter that formats through [ZorphyEmitter] at [pageWidth]
  /// (the shared `defaultPageWidth` by default).
  MockFixtureEmitter({int pageWidth = ZorphyEmitter.defaultPageWidth})
    : _emitter = ZorphyEmitter.withPageWidth(pageWidth);

  /// Emits one `<Name>MockData` class per node of [root]'s hierarchy — the
  /// root and every concrete leaf below it, in depth-first pre-order — so a
  /// root's rotation arms resolve against classes emitted by the same call.
  ///
  /// A node whose declaration carries type parameters is SKIPPED, along with
  /// everything below it: `Box<T>MockData` and `Box<T>.fromTrusted(...)` are
  /// not legal Dart, and `T` is not a type this seeder can produce a value for.
  /// That is the same fail-closed posture the generator takes for a generic
  /// hierarchy (`PatchGenerator.shouldGenerate`), and it is why a generator
  /// calling this per node never sees a class it cannot compile.
  ///
  /// [mockSeeds] maps a FIELD name to its `@ZorphyMock` hint; the hint applies
  /// wherever that name is seeded in this hierarchy.
  String emit(
    ZorphyNodeIr root, {
    Map<String, ZorphyMock> mockSeeds = const {},
    Set<String> knownContracts = const {},
  }) {
    final specs = <Spec>[];
    // Collect the CONCRETE names first: a field may reference a leaf that a
    // depth-first walk has not reached yet, and the seed classifier must know
    // every MockData this call emits before it decides a field is seedable.
    // [knownContracts] carries the names emitted by the OTHER roots of the
    // same library (a union root referenced from an entity), whose MockData
    // classes land in the same shared part.
    final contracts = <String>{...knownContracts};
    void collect(ZorphyNodeIr node) {
      if (node.typeParameters.isNotEmpty) return;
      contracts.add(node.cleanName);
      for (final child in node.directSubTypes) {
        collect(child);
      }
    }

    collect(root);
    _knownContracts = contracts;
    void walk(ZorphyNodeIr node) {
      if (node.typeParameters.isNotEmpty) return;
      specs.add(_classSpec(node, mockSeeds));
      if (_supportsWireFixtures(node)) {
        specs.add(_wireFixturesClassSpec(node));
      }
      for (final child in node.directSubTypes) {
        walk(child);
      }
    }

    walk(root);
    return _emitter.emitSpecs(specs);
  }

  /// Emits the `<Name>MockData` class for [node] alone.
  ///
  /// A node with subtypes emits the rotation across them, so the caller must
  /// also emit those leaves for the arms to resolve — use [emit] for a whole
  /// hierarchy, or compose the per-node results into one library.
  ///
  /// A GENERIC node emits nothing (an empty string, like
  /// `PolymorphicPatchEmitter.emitRoot` for an unemittable root): there is no
  /// legal declaration to produce, and silently approximating one would hand
  /// the caller source that does not compile.
  String emitForNode(
    ZorphyNodeIr node, {
    Map<String, ZorphyMock> mockSeeds = const {},
  }) {
    if (node.typeParameters.isNotEmpty) return '';
    // Only this node's MockData is emitted, so a field may recurse into this
    // node alone (a self-reference is depth-guarded); a child's MockData is
    // not in this output and must not be named.
    _knownContracts = {node.cleanName};
    final specs = <Spec>[_classSpec(node, mockSeeds)];
    if (_supportsWireFixtures(node)) {
      specs.add(_wireFixturesClassSpec(node));
    }
    return _emitter.emitSpecs(specs);
  }

  /// The `<Name>MockData` class name for [node].
  static String mockDataName(ZorphyNodeIr node) => '${node.cleanName}MockData';

  /// Whether [field]'s patch carries a raw value through a `with<Name>`
  /// builder.
  ///
  /// A `$`-prefixed nested reference carries a `PatchNested` instead, and an
  /// abstract/sealed form (`$$Node`) has no concrete patch to instantiate, so
  /// neither has a builder this sample can call. The `$` test is on the
  /// RESOLVED type, not on the leading character: `List<$CategoryNode>` and
  /// `Map<String, $Tag>` are the common shapes, and a `startsWith(r'$')` gate
  /// let them through to a `List<String>` seed the field would reject.
  static bool hasFluentBuilder(ZorphyFieldIr field) {
    final type = field.type.trim();
    if (type.isEmpty) return false;
    if (type.contains('Function')) return false;
    if (_namesZorphyType(type)) return false;
    return true;
  }

  /// The whole payload of [node], nearest declaration first: its own fields,
  /// then each ancestor's, with the first declaration of a name winning.
  static List<ZorphyFieldIr> payloadFields(ZorphyNodeIr node) {
    final seen = <String>{};
    final payload = <ZorphyFieldIr>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (seen.add(field.name)) payload.add(field);
      }
    }
    return payload;
  }

  /// Every concrete leaf at or below [node], depth-first — the rotation order.
  ///
  /// A node that is itself a leaf answers `[node]`, so a non-polymorphic
  /// entity still sees a non-empty list and the caller can tell "no hierarchy"
  /// from "empty hierarchy".
  static List<ZorphyNodeIr> leavesOf(ZorphyNodeIr node) {
    final out = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      if (current.isConcreteLeaf) {
        out.add(current);
        return;
      }
      for (final child in current.directSubTypes) {
        walk(child);
      }
    }

    walk(node);
    return out;
  }

  /// The field name as a patch member: a private field's underscore is dropped
  /// by the fluent builders, so the sample addresses the same name they do.
  static String memberName(String name) =>
      name.startsWith('_') ? name.substring(1) : name;

  /// A lowercase identifier fragment derived from [name].
  ///
  /// Deliberately allocation-light and free of `StringBuffer`, matching the
  /// issue's structural gate.
  static String slug(String name) => memberName(name)
      .split('')
      .map(
        (char) =>
            RegExp('[A-Za-z0-9]').hasMatch(char) ? char.toLowerCase() : '-',
      )
      .join();

  /// The `<Name>WireFixtures` class name for [node].
  static String wireFixturesName(ZorphyNodeIr node) =>
      '${node.cleanName}WireFixtures';
}

/// The default monetary amount the `price` preset renders.
///
/// A constant rather than a seed-derived value: a price names a SHAPE ("a
/// monetary amount with minor units"), and a varying one would make a golden
/// fixture churn without telling its reader anything.
const num defaultMockPrice = 19.99;

/// A deterministic identifier for [slug] at [seed].
///
/// Shaped like a UUID (8-4-4-4-12) so a consumer that parses ids keeps working,
/// but derived purely from its inputs — never from `Random`, whose sequence is
/// not part of this contract.
///
/// Every group is a fixed-width slice of the hash rendered in UNSIGNED space:
/// Dart's `int` is 64-bit SIGNED, so `hash & 0xFFFFFFFFFFFFFFFF` is a no-op
/// (`0xFFFFFFFFFFFFFFFF == -1`) and `toRadixString(16)` then renders a leading
/// `-`. Masking with `0x7FFFFFFFFFFFFFFF` keeps the high bit clear, and
/// `padLeft` per group keeps each slice its declared width — a consumer that
/// validates ids with the canonical regex depends on both.
String uuidSeed(String slug, int seed) {
  var hash = 0xcbf29ce484222325;
  for (final unit in '$slug-$seed'.codeUnits) {
    hash = (hash ^ unit) * 0x100000001b3;
    hash &= 0xFFFFFFFFFFFFFFFF;
  }
  final bits = hash & 0x7FFFFFFFFFFFFFFF;
  final hex = bits.toRadixString(16).padLeft(16, '0');
  final tail = (bits & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-4'
      '${hex.substring(12, 15)}-8'
      '${((bits >> 12) & 0x3FF).toRadixString(16).padLeft(3, '0')}'
      '-$tail${hex.substring(0, 4)}';
}
