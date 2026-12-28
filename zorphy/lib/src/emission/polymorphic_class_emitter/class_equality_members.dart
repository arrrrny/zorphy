/// Equality, hashCode and toString members.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

extension _PolymorphicClassEqualityMembers on PolymorphicClassEmitter {
  /// `<Class>CopyWith<T> get copyWith => _<Class>CopyWith<T>(this);`
  ///
  /// `copyWith` is a GETTER returning a callable, not a method (issue #432):
  /// the public `<Class>CopyWith` interface types every parameter strictly
  /// (`T? staleData`), so an invalid argument is a COMPILE-time error, while
  /// the private carrier's `call` widens the parameters to
  /// `Object? = _sentinel` — a valid contravariant override — keeping the
  /// sentinel's three-way semantics: omitted keeps the value, an explicit
  /// `null` CLEARS a nullable field, and a value replaces it. A method-shaped
  /// `copyWith({Object? staleData = _sentinel, ...})` with an `as T?` cast
  /// instead accepted any value at compile time and crashed at runtime.
  ///
  /// A generic class keeps its type arguments in both the return type and the
  /// `fromTrusted` call (`SliceLoadingCopyWith<T> get copyWith`): the bare
  /// name would re-instantiate them as `dynamic` and lose the receiver's
  /// argument.
  Method _copyWithGetter(
    ZorphyNodeIr node,
    List<PolymorphicField> fields, {
    bool copyWithOverride = false,
  }) {
    final typeArgs = PolymorphicClassEmitter.typeArgumentList(node);
    return Method((m) {
      m.type = MethodType.getter;
      m.name = 'copyWith';
      // #1399: a leaf whose parent is a cross-library base overrides that
      // base's abstract `copyWith` getter — the return type is covariant
      // (`<Leaf>CopyWith implements <Parent>CopyWith`), so the override is
      // valid and lint-clean under `--fatal-infos`.
      if (copyWithOverride) m.annotations.add(refer('override'));
      m.returns = referType('${node.cleanName}CopyWith$typeArgs');
      m.lambda = true;
      m.body = Code('_${node.cleanName}CopyWith$typeArgs(this)');
    });
  }

  /// `==` — identity short-circuit, a runtime-type guard so a sibling leaf
  /// never compares equal, then every declared field.
  ///
  /// The member NAME is `operator ==` (see below): a bare `==` would emit
  /// `bool ==(Object other)`, which is not Dart.
  Method _equals(ZorphyNodeIr node, List<PolymorphicField> fields) {
    return Method((m) {
      m.returns = referType('bool');
      m.annotations.add(refer('override'));
      m.requiredParameters.add(
        Parameter((p) {
          p.name = 'other';
          p.type = referType('Object');
        }),
      );
      final checks = [
        // The left reference is qualified with `this.`: a field literally named
        // `other` would otherwise resolve to the equality PARAMETER, making
        // `other == other.other` compare the parameter to itself.
        // A snapshotted collection is a DIFFERENT instance on every value, so
        // a plain `==` compares identities and breaks `value == value.copyWith()`;
        // those fields compare their contents instead (#285 review).
        for (final field in fields)
          _comparesByContent(node, field)
              ? 'ZorphyCollections.equals('
                    'this.${field.name}, other.${field.name})'
              : 'this.${field.name} == other.${field.name}',
      ];
      // `operator ==` is the method NAME (the repo's own convention in
      // `equals_tostring_generator.dart`); a bare `==` name emits
      // `bool ==(Object other)`, which is not Dart.
      m.name = 'operator ==';
      m.body = Code(
        checks.isEmpty
            ? 'if (identical(this, other)) return true;\n'
                  'return other is ${node.cleanName};'
            : 'if (identical(this, other)) return true;\n'
                  'return other is ${node.cleanName} && ${checks.join(' && ')};',
      );
    });
  }

  /// `hashCode` — every declared field, so equal instances hash equal.
  ///
  /// A fieldless (nullary) leaf has no field list to hash, so it defers to
  /// [_nullaryHashCode], whose rule is the one `==` uses: `==` is
  /// `other is <Leaf>` and therefore blind to the type argument. A leaf WITH
  /// fields hashes `Object.hashAll` over them.
  Method _hashCode(ZorphyNodeIr node, List<PolymorphicField> fields) {
    return Method((m) {
      m.type = MethodType.getter;
      m.name = 'hashCode';
      m.returns = referType('int');
      m.annotations.add(refer('override'));
      m.lambda = true;
      m.body = Code(
        // `Object.hash` requires 2..20 positional arguments: a one-field leaf
        // (`Object.hash(x)`) and a >20-field leaf both fail to compile.
        // `Object.hashAll` accepts any nonempty iterable, covering both ends.
        fields.isEmpty
            ? _nullaryHashCode(node)
            : 'Object.hashAll([${[for (final f in fields) _comparesByContent(node, f) ? 'ZorphyCollections.hash(${f.name})' : f.name].join(', ')}])',
      );
    });
  }

  /// `hashCode` for a fieldless (nullary) leaf.
  ///
  /// A nullary leaf's `==` is `other is <Leaf>` (see [_equals]) — it ignores
  /// every type argument, so `AsyncSliceIdle<int>() == AsyncSliceIdle<String>()`.
  /// `runtimeType.hashCode` would include the type argument and disagree with
  /// `==` across element types, breaking the `a == b => a.hashCode ==
  /// b.hashCode` contract (#474). A generic leaf therefore hashes to a
  /// per-class constant that does not depend on `T` — the string literal's
  /// hash — matching the `==` that ignores `T`. A non-generic leaf's
  /// `runtimeType` already carries no type argument, so it stays as-is.
  String _nullaryHashCode(ZorphyNodeIr node) => node.typeParameters.isEmpty
      ? 'runtimeType.hashCode'
      : "'${node.cleanName}'.hashCode";

  /// `toString` — the class name and every field, in declaration order.
  Method _toString(ZorphyNodeIr node, List<PolymorphicField> fields) {
    return Method((m) {
      m.name = 'toString';
      m.returns = referType('String');
      m.annotations.add(refer('override'));
      // The label is emitted source (so a `$`-bearing name is escaped); the
      // value slot is a braced interpolation, which a `$`-bearing field needs
      // (`$$all` alone would parse as an escaped `$` plus `all`). A
      // `@ZorphyRedacted()` field keeps its label but gets a fixed marker
      // instead of the interpolation, so its value never reaches the string.
      final rendered = fields
          .map(
            (f) =>
                '${dartStringContents(f.name)}: '
                '${f.isRedacted ? redactedMarker : '\${${f.name}}'}',
          )
          .join(', ');
      m.lambda = true;
      m.body = Code(
        fields.isEmpty
            ? dartStringLiteral(node.cleanName)
            : "'${dartStringContents(node.cleanName)}($rendered)'",
      );
    });
  }
}
