import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart' hide Expression;
import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';

import 'model.dart';
part 'mapping_internal.dart';

/// Renders a [FreezedClassModel] as zorphy v3 source text.
///
/// v3 has no presets and no `generate*` toggles (issue #176 / #233): a class
/// is annotated with exactly ONE zero-toggle archetype that names what it IS,
/// and the wire codecs (`fromWire`/`toWire`) are generated unconditionally.
/// The mapping is therefore archetype-only:
///
/// - a class with a `String id` field → `@ZorphyEntity(principalKey: #id)`
/// - any other plain class → `@ZorphyValue()`
/// - a union → a `@ZorphyUnion()` root with redirecting factories plus one
///   concrete `@ZorphyValue() class $Variant implements $$Root` per variant
/// - `@Default(expr)` → `@JsonKey(defaultValue: expr)` on the getter (the
///   field default is a constructor concern the archetype keeps)
/// - `@JsonKey(...)` → preserved verbatim on the getter
/// - field types referencing other migrated classes are rewritten to
///   zorphy's `$`-prefixed form (`Address` → `$Address`,
///   `List<CartItem>` → `List<$CartItem>`)
///
/// `@ExchangeableObject` / `@ExchangeableEnum` dialect (the custom codegen
/// annotations used by flutter_inappwebview forks):
/// - value object → `@ZorphyValue() abstract class $Foo { T get x; }`
/// - constructor `= expr` defaults → `@JsonKey(defaultValue: expr)` on the
///   getter
/// - class/enum name `Foo_` → `$Foo` / `enum Foo`
/// - field types referencing other classes converted in the same run lose
///   the codegen `_` suffix (`URLRequest_` → `URLRequest`) — the concrete
///   sibling form the generator recovers from source (zorphy #351)
/// - class-based enum → plain Dart `enum Foo { A, B, C }`
///
/// Every declaration is built as a `package:code_builder` spec and formatted
/// once (issue #368): no structural `StringBuffer` emission. The only raw
/// spans are preserved source fragments code_builder cannot represent as
/// typed nodes — a migrated static factory's body, and verbatim `@JsonKey`
/// annotations carried over from the source.
class ZorphyRenderer {
  /// Names of freezed classes being migrated alongside — their references
  /// in field types get the `$` prefix.
  final Set<String> siblingClassNames;

  /// Creates a renderer. [siblingClassNames] should contain every freezed
  /// class detected in the migration run (all files), so cross-references
  /// are rewritten consistently.
  ZorphyRenderer({Set<String>? siblingClassNames})
    : siblingClassNames = siblingClassNames ?? const {};

  /// Renders the replacement source for [model]. Caller guarantees
  /// [FreezedClassModel.isMigratable].
  String render(FreezedClassModel model) {
    final specs = switch (model.dialect) {
      ModelDialect.freezed =>
        model.isUnion ? _unionSpecs(model) : [_simpleClassSpec(model)],
      ModelDialect.exchangeableObject => [_exchangeableObjectSpec(model)],
      ModelDialect.exchangeableEnum => [_exchangeableEnumSpec(model)],
    };
    // Emit format-clean code: the rendered fragment is the only span the
    // migrator rewrites, so formatting it (rather than the whole file) keeps
    // untouched source byte-for-byte while guaranteeing the inserted class is
    // idiomatic and matches `dart format` (the golden fixtures compare the
    // migrator's output byte-for-byte and CI runs `dart format --set-exit-if-
    // changed .`).
    return _emit(specs).trimRight();
  }

  /// Rewrites a field type for the exchangeable dialect: references to
  /// classes being converted in the same run drop the codegen `_` suffix
  /// (`URLRequest_` → `URLRequest`). Non-sibling types pass through.
  String _convertExchangeableType(String type) {
    var result = type;
    for (final name in siblingClassNames) {
      result = result.replaceAllMapped(
        RegExp('(?<!\\w)${name}_(?!\\w)'),
        (m) => name,
      );
    }
    return result;
  }

  /// Rewrites a field type, `$`-prefixing references to migrated classes.
  /// Handles nullability, generics and nested collections
  /// (`List<CartItem>?` → `List<$CartItem>?`).
  String convertType(String type) {
    if (siblingClassNames.isEmpty) return type;
    // Every sibling matches in ONE pass over the original text. Rewriting
    // sibling by sibling rescans the text the previous pass just wrote, so with
    // both `Foo` and `$Foo` being migrated an original `Foo` became `$Foo` and
    // was then re-matched as a `$Foo` reference — `$$Foo`.
    final pattern = RegExp(
      // The boundary classes are spelled with a RAW string: `\w` is not a
      // Dart escape, so in a plain literal it loses its backslash and the
      // guard silently degrades to "not `w`" — which rewrote `AddressBook`
      // to `$AddressBook` and `ShippingAddress` to `Shipping$Address`
      // whenever `Address` was also being migrated (issue #825).
      // The names are escaped too: a Dart identifier may contain `$`, and an
      // unescaped `Foo$` would put an end-of-input anchor inside the
      // alternation, so the name would match nothing and the rewrite would be
      // silently dropped. Same guard `_parseStaticFactory` uses below.
      // The right boundary rejects `$` as well, so a `Foo$` sibling does not
      // match inside the distinct identifier `Foo$$Bar`.
      r'(?<![\$\w])(' +
          siblingClassNames.map(RegExp.escape).join('|') +
          r')(?![$\w])',
    );
    return type.replaceAllMapped(pattern, (m) => '\$${m[1]}');
  }

  /// The zero-preset archetype annotation for a plain (non-union) class:
  /// `@ZorphyEntity(principalKey: #id)` when the class carries a `String id`
  /// field, otherwise `@ZorphyValue()`.
  Expression _annotationFor(FreezedClassModel model) => model.hasStringId
      ? refer('ZorphyEntity')
            .call([], {'principalKey': CodeExpression(Code('#id'))})
      : refer('ZorphyValue').call([]);

  Class _simpleClassSpec(FreezedClassModel model) {
    return Class((c) {
      c
        ..name = '\$${model.name}'
        ..abstract = true
        ..types.addAll(model.typeParameters.map(refer))
        ..annotations.add(_annotationFor(model));
      c.docs.addAll(_classDocs(model.docComment));
      for (final field in model.fields) {
        c.methods.add(_getterSpec(field, convertType(field.type)));
      }
    });
  }

  /// Renders an `@ExchangeableObject()` value object as a `@ZorphyValue()`
  /// archetype (the v3 zero-preset value surface; wire codecs are emitted
  /// unconditionally, so there is no `generateJson`/`generateCompareTo`
  /// toggle to carry).
  Class _exchangeableObjectSpec(FreezedClassModel model) {
    return Class((c) {
      c
        ..name = '\$${model.name}'
        ..abstract = true
        ..annotations.add(refer('ZorphyValue').call([]));
      c.docs.addAll(_classDocs(model.docComment));
      for (final field in model.fields) {
        c.methods.add(_exchangeableFieldGetter(field));
      }
      for (final methodSource in model.staticMethods) {
        c.methods.add(_parseStaticFactory(methodSource, model.name));
      }
    });
  }

  Method _exchangeableFieldGetter(FreezedField field) {
    final docs = <String>[];
    if (field.docComment != null) {
      docs.addAll(_sanitizeDoc(field.docComment!).split('\n'));
    }
    final annotations = <Expression>[
      if (field.defaultExpression != null)
        _annotationExpression(
          '@JsonKey(defaultValue: ${field.defaultExpression})',
        ),
    ];
    return Method((m) {
      m
        ..name = field.name
        ..type = MethodType.getter
        ..returns = refer(_convertExchangeableType(field.type))
        ..docs.addAll(docs)
        ..annotations.addAll(annotations);
    });
  }

  List<Spec> _unionSpecs(FreezedClassModel model) {
    // v3 union: a `@ZorphyUnion()` root carrying redirecting factories, plus
    // one CONCRETE `@ZorphyValue() class $Variant implements $$Root` per
    // variant. A redirecting factory cannot target an abstract class, so the
    // variants are concrete `class` declarations with `final` fields and a
    // `const` constructor — exactly the shape the v3 generator recovers.
    final rootName = '\$\$${model.name}';
    final specs = <Spec>[
      Class((c) {
        c
          ..name = rootName
          ..abstract = true
          ..types.addAll(model.typeParameters.map(refer))
          ..annotations.add(refer('ZorphyUnion').call([]));
        c.docs.addAll(_classDocs(model.docComment));
        for (final variant in model.variants) {
          c.constructors.add(
            Constructor((cb) {
              cb
                ..name = variant.factoryName
                ..factory = true
                ..redirect = refer('\$${variant.className}');
              for (final field in variant.fields) {
                cb.requiredParameters.add(
                  Parameter(
                    (p) => p
                      ..name = field.name
                      ..type = refer(convertType(field.type)),
                  ),
                );
              }
            }),
          );
        }
      }),
    ];

    for (final variant in model.variants) {
      specs.add(
        Class((c) {
          c
            ..name = '\$${variant.className}'
            ..annotations.add(refer('ZorphyValue').call([]))
            ..implements.add(refer(rootName))
            ..types.addAll(model.typeParameters.map(refer));
          for (final field in variant.fields) {
            final docs = <String>[];
            final annotations = <Expression>[];
            // Same annotation-aware path a plain class field takes: the
            // concrete `final` declaration keeps any @JsonKey / @Default the
            // freezed factory parameter carried (they used to be dropped
            // here).
            _applyFieldAnnotations(docs, annotations, field);
            c.fields.add(
              Field(
                (f) => f
                  ..name = field.name
                  ..type = refer(convertType(field.type))
                  ..modifier = FieldModifier.final$
                  ..docs.addAll(docs)
                  ..annotations.addAll(annotations),
              ),
            );
          }
          c.constructors.add(
            Constructor((cb) {
              cb.constant = true;
              for (final field in variant.fields) {
                cb.requiredParameters.add(
                  Parameter(
                    (p) => p
                      ..name = field.name
                      ..toThis = true,
                  ),
                );
              }
            }),
          );
        }),
      );
    }
    return specs;
  }
}
