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

  /// Diagnostics recorded during [render]: static factories that could not be
  /// re-parsed as methods are skipped and described here instead of aborting
  /// the migration with a `StateError` (issue #1588). Surface them after
  /// rendering to get a clean diagnostic for the skipped factories.
  final List<String> warnings = <String>[];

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
        RegExp('(?<!\\w)${RegExp.escape(name)}_(?!\\w)'),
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
  /// `@ZorphyEntity(principalKey: #id)` when the class is an aggregate root
  /// (a non-generic class with a `String`/`int id` field), otherwise
  /// `@ZorphyValue()`. Generic classes are never entity roots (issue #1459).
  Expression _annotationFor(FreezedClassModel model) => model.hasEntityId
      ? refer('ZorphyEntity')
            .call([], {'principalKey': CodeExpression(Code('#id'))})
      : refer('ZorphyValue').call([]);

  /// Builds constructor parameters from [fields], preserving (when
  /// [preserveForm]) or forcing (named) the named/positional form and
  /// carrying defaults. [thisAssignment] marks `this.x` parameters (a
  /// concrete constructor, types inferred from the fields) rather than
  /// forwarded redirecting-factory parameters (which carry explicit types).
  ///
  /// code_builder emits `requiredParameters` as POSITIONAL and only braces
  /// `optionalParameters`, so named params are placed in `optionalParameters`
  /// (flagged `required` when they have no default) — putting a required
  /// named param in `requiredParameters` emits invalid positional `required`.
  void _addCtorParameters(
    ConstructorBuilder cb,
    List<FreezedField> fields, {
    required bool preserveForm,
    required bool thisAssignment,
    required bool withTypes,
  }) {
    for (final field in fields) {
      final named = preserveForm ? field.isNamedParam : true;
      final hasDefault = field.defaultExpression != null;
      final isRequired = field.isRequired && !hasDefault;
      final param = Parameter(
        (p) => p
          ..name = field.name
          ..named = named
          ..toThis = thisAssignment
          ..required = named && isRequired
          ..defaultTo = hasDefault
              ? Code(_constDefault(field.defaultExpression!))
              : null
          ..type = withTypes ? refer(convertType(field.type)) : null,
      );
      if (named) {
        cb.optionalParameters.add(param);
      } else if (isRequired) {
        cb.requiredParameters.add(param);
      } else {
        cb.optionalParameters.add(param);
      }
    }
  }

  /// Prefixes a collection-literal default with `const`, because an optional
  /// parameter default must be a constant expression (`this.x = []` does not
  /// compile; `this.x = const []` does) — issue #1459. Scalars and identifiers
  /// are already constant and are returned untouched.
  String _constDefault(String expression) {
    final e = expression.trim();
    if (e.startsWith('const ')) return expression;
    final isCollection =
        e.startsWith('[') ||
        e.startsWith('{') ||
        RegExp(r'^<[^>]*>[\[\{]').hasMatch(e);
    return isCollection ? 'const $e' : expression;
  }

  /// A `const` constructor assigning the fields (concrete class constructor).
  Constructor _constConstructor(
    List<FreezedField> fields, {
    required bool preserveForm,
  }) {
    return Constructor((cb) {
      cb.constant = true;
      _addCtorParameters(
        cb,
        fields,
        preserveForm: preserveForm,
        thisAssignment: true,
        withTypes: false,
      );
    });
  }

  /// The reference to a generated variant/root, with type arguments when the
  /// model is generic (`$Ok` vs `$Ok<T>`, `$$Result` vs `$$Result<T>`).
  Reference _zorphyRef(String symbol, List<String> typeParameters) {
    if (typeParameters.isEmpty) return refer(symbol);
    return TypeReference((b) {
      b.symbol = symbol;
      b.types.addAll(typeParameters.map(refer).toList());
    });
  }

  /// A redirecting factory on the union root, mirroring the variant's
  /// parameters (named/positional form and defaults) and pointing at the
  /// parameterized variant for a generic union.
  Constructor _redirectingFactory(
    UnionVariant variant,
    List<String> typeParameters,
  ) {
    return Constructor((cb) {
      cb.factory = true;
      final name = variant.factoryName;
      if (name != null) cb.name = name;
      cb.redirect = _zorphyRef('\$${variant.className}', typeParameters);
      _addCtorParameters(
        cb,
        variant.fields,
        preserveForm: true,
        thisAssignment: false,
        withTypes: true,
      );
    });
  }

  Class _simpleClassSpec(FreezedClassModel model) {
    return Class((c) {
      c
        ..name = '\$${model.name}'
        ..abstract = true
        ..types.addAll(model.typeParameters.map(refer))
        ..annotations.add(_annotationFor(model));
      c.docs.addAll(_classDocs(model.docComment));
      for (final field in model.fields) {
        final docs = <String>[];
        final annotations = <Expression>[];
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
      // v3: concrete final fields + a const constructor carrying the
      // defaults — never a getter + a dead @JsonKey(defaultValue:).
      c.constructors.add(_constConstructor(model.fields, preserveForm: false));
    });
  }

  /// Emits the doc comment and the preserved `@JsonKey(...)` annotations a
  /// freezed field carries, on a concrete final field.
  ///
  /// A `@Default(expr)` is NOT emitted here: it becomes a `const $Class({ ...
  /// this.field = expr})` constructor parameter instead. Emitting
  /// `@JsonKey(defaultValue: expr)` would be a dead annotation — v3's
  /// `HierarchyResolver` never reads it, so the default would silently
  /// disappear (issue #1459).
  void _applyFieldAnnotations(
    List<String> docs,
    List<Expression> annotations,
    FreezedField field,
  ) {
    if (field.docComment != null) {
      docs.addAll(_sanitizeDoc(field.docComment!).split('\n'));
    }
    for (final jsonKey in field.jsonKeyAnnotations) {
      annotations.add(_annotationExpression(jsonKey));
    }
  }

  /// A preserved source annotation (`@JsonKey(...)`) as a code_builder
  /// annotation expression. The leading `@` is stripped — the emitter writes
  /// it — and the rest is carried verbatim as a `Code` span.
  Expression _annotationExpression(String annotation) {
    final body = annotation.startsWith('@')
        ? annotation.substring(1)
        : annotation;
    return CodeExpression(Code(body));
  }

  /// Renders an `@ExchangeableObject()` value object as a `@ZorphyValue()`
  /// archetype with concrete `final` fields and a `const` named constructor
  /// (defaults carried there, never a dead `@JsonKey(defaultValue:)`), plus
  /// its preserved static factories.
  Class _exchangeableObjectSpec(FreezedClassModel model) {
    return Class((c) {
      c
        ..name = '\$${model.name}'
        ..abstract = true
        ..types.addAll(model.typeParameters.map(refer))
        ..annotations.add(refer('ZorphyValue').call([]));
      c.docs.addAll(_classDocs(model.docComment));
      for (final field in model.fields) {
        final docs = <String>[];
        final annotations = <Expression>[];
        _applyFieldAnnotations(docs, annotations, field);
        c.fields.add(
          Field(
            (f) => f
              ..name = field.name
              ..type = refer(_convertExchangeableType(field.type))
              ..modifier = FieldModifier.final$
              ..docs.addAll(docs)
              ..annotations.addAll(annotations),
          ),
        );
      }
      c.constructors.add(_constConstructor(model.fields, preserveForm: false));
      for (final methodSource in model.staticMethods) {
        final method = _parseStaticFactory(methodSource, model.name);
        if (method != null) c.methods.add(method);
      }
    });
  }

  /// Emits a preserved static factory on the `$` class, re-pointing the
  /// codegen `Name_` back to the generated concrete `Name`.
  ///
  /// The signature is reconstructed as a typed code_builder [Method] (the
  /// class body has no raw-code member); only the method BODY is carried as a
  /// `Code` span, because it is an arbitrary preserved source fragment. The
  /// source is captured from the start of its line (including the original
  /// indentation and doc comment), so the re-pointing and re-parse keep its
  /// documentation. Re-point `Name_` ONLY in identifier positions: string
  /// literals and comments are preserved verbatim, so a factory body may
  /// still legitimately mention the old name (a user-facing tag, a doc
  /// reference) without corruption.
  Method? _parseStaticFactory(String methodSource, String name) {
    final oldName = '${name}_';
    // The source is captured from the start of its line (including the
    // original indentation), so no re-indent pass is needed here. Re-point
    // `Name_` ONLY in identifier positions: string literals and comments are
    // preserved verbatim, so a factory body may still legitimately mention
    // the old name (a user-facing tag, a doc reference) without corruption.
    final re = RegExp(
      r'''(["'])(?:\\.|(?!\1).)*\1|//[^\n]*|/\*[\s\S]*?\*/|\b''' +
          RegExp.escape(oldName) +
          r'''\b''',
    );
    final reindented = methodSource.replaceAllMapped(
      re,
      (m) => m.group(0) == oldName ? name : m.group(0)!,
    );

    // The doc comment travels with the preserved source (the detector
    // captures from the start of the member's line, including its `///`
    // lines). Pull those leading lines out so they ride on the reconstructed
    // method; the analyzer parse below sees the signature/body only.
    final docLines = <String>[];
    final bodyLines = <String>[];
    var seenSignature = false;
    for (final line in reindented.split('\n')) {
      final trimmed = line.trimLeft();
      if (!seenSignature && trimmed.startsWith('///')) {
        docLines.add(trimmed);
        continue;
      }
      seenSignature = true;
      bodyLines.add(line);
    }
    final signatureSource = bodyLines.join('\n');

    final wrapped = 'class __ZorphyFactoryHolder {\n$signatureSource\n}';
    final unit = parseString(content: wrapped, throwIfDiagnostics: false).unit;
    // #1588: an empty/malformed static factory must not throw `StateError`
    // from an unchecked `.first`. Check the holder and the method list before
    // touching `.first`, skip the factory, and record a structured diagnostic
    // in [warnings] instead so the migration reports it and carries on.
    final holders = unit.declarations.whereType<ClassDeclaration>();
    if (holders.isEmpty) {
      warnings.add(
        _skippedFactoryWarning(
          name,
          methodSource,
          'no class declaration to hold the method',
        ),
      );
      return null;
    }
    final holder = holders.first;
    final methods = holder.body.childEntities.whereType<MethodDeclaration>();
    if (methods.isEmpty) {
      warnings.add(
        _skippedFactoryWarning(name, methodSource, 'no method declaration'),
      );
      return null;
    }
    final method = methods.first;

    return Method((b) {
      b
        ..name = method.name.lexeme
        ..static = true
        ..returns = refer(method.returnType?.toSource() ?? 'void')
        ..docs.addAll(docLines);
      // A static getter (`static Foo_ get empty => Foo_();`) is admitted by the
      // detector's static+return-type guard; keep it a getter so `$Foo.empty`
      // stays a `Foo` rather than a function.
      if (method.isGetter) b.type = MethodType.getter;
      for (final t
          in method.typeParameters?.typeParameters ?? const <TypeParameter>[]) {
        b.types.add(refer(t.toSource()));
      }
      for (final a in method.metadata) {
        b.annotations.add(_annotationExpression(a.toSource()));
      }
      for (final p
          in method.parameters?.parameters ?? const <FormalParameter>[]) {
        final param = Parameter((pb) {
          pb.name = p.name?.lexeme ?? 'x';
          // `p.type` on a function-typed parameter (`int decode(String text)`)
          // is only the callback's return type; reconstruct the full function
          // type from its suffix so the preserved body still calls a function,
          // not an `int`.
          final suffix = p.functionTypedSuffix;
          String? typeSource;
          if (suffix != null) {
            final typeParams = suffix.typeParameters?.toSource() ?? '';
            final question = suffix.question != null ? '?' : '';
            typeSource =
                '${p.type?.toSource() ?? 'void'} Function'
                '$typeParams${suffix.formalParameters.toSource()}$question';
          } else {
            typeSource = p.type?.toSource();
          }
          if (typeSource != null) pb.type = refer(typeSource);
          for (final a in p.metadata) {
            pb.annotations.add(_annotationExpression(a.toSource()));
          }
          if (p is FieldFormalParameter) pb.toThis = true;
          if (p is SuperFormalParameter) pb.toSuper = true;
          final def = p.defaultClause?.value.toSource();
          if (def != null) pb.defaultTo = Code(def);
          if (p.isRequiredNamed) {
            pb.named = true;
            pb.required = true;
          } else if (p.isOptionalNamed) {
            pb.named = true;
          }
        });
        if (p.isRequiredPositional) {
          b.requiredParameters.add(param);
        } else {
          b.optionalParameters.add(param);
        }
      }
      final body = method.body;
      if (body is BlockFunctionBody) {
        b.body = Code(
          wrapped.substring(
            body.block.leftBracket.end,
            body.block.rightBracket.offset,
          ),
        );
      } else if (body is ExpressionFunctionBody) {
        b
          ..lambda = true
          ..body = Code(
            wrapped.substring(body.expression.offset, body.expression.end),
          );
      }
      if (body.isAsynchronous) {
        b.modifier = body.isGenerator
            ? MethodModifier.asyncStar
            : MethodModifier.async;
      }
    });
  }

  /// Builds the diagnostic recorded when a static factory cannot be parsed
  /// back into a [Method]: the class, a short source snippet, and why (#1588).
  String _skippedFactoryWarning(
    String name,
    String methodSource,
    String reason,
  ) {
    final snippet = methodSource.trim().replaceAll('\n', ' ');
    final shown = snippet.length > 120
        ? '${snippet.substring(0, 120)}…'
        : snippet;
    return '$name: skipped static factory ($reason): $shown';
  }

  /// Renders an `@ExchangeableEnum()` class-based enum as a plain Dart
  /// enum. Member names and declaration order (== the old wire order) are
  /// preserved; doc comments are kept on the members.
  Enum _exchangeableEnumSpec(FreezedClassModel model) {
    return Enum((e) {
      e.name = model.name;
      e.docs.addAll(_classDocs(model.docComment));
      for (var i = 0; i < model.enumMembers.length; i++) {
        final doc = model.enumMemberDocs.length > i
            ? model.enumMemberDocs[i]
            : null;
        e.values.add(
          EnumValue((v) {
            v.name = model.enumMembers[i];
            if (doc != null) v.docs.addAll(doc.split('\n'));
          }),
        );
      }
    });
  }

  /// Adds the class-level doc comment to [builder]'s docs.
  ///
  /// Doc comments are preserved VERBATIM — including the space after `///`,
  /// which the zorphy emitter itself uses (`/// Some text`); stripping it
  /// glued the text to the marker and was a bug (issue #1459). The one form
  /// normalized is the `///-` dash (some generators treat `-` as a list
  /// marker), which becomes a normal spaced doc comment with the content
  /// intact.
  List<String> _classDocs(String? doc) =>
      doc == null ? const [] : _sanitizeDoc(doc).split('\n');

  String _sanitizeDoc(String doc) => doc.replaceAll('///- ', '/// ');

  List<Spec> _unionSpecs(FreezedClassModel model) {
    // v3 union: a `@ZorphyUnion()` root carrying redirecting factories, plus
    // one CONCRETE `@ZorphyValue() class $Variant implements $$Root<T>` per
    // variant with `final` fields and a `const` constructor. A redirecting
    // factory cannot target an abstract class, so the variants are concrete
    // `class` declarations with `final` fields and a `const` constructor.
    // Variant parameters keep their named/positional form and defaults, and a
    // generic union keeps `<T>` on the redirects and the `implements`.
    final rootName = '\$\$${model.name}';
    final typeParameters = model.typeParameters;
    final specs = <Spec>[
      Class((c) {
        c
          ..name = rootName
          ..abstract = true
          ..types.addAll(typeParameters.map(refer))
          ..annotations.add(refer('ZorphyUnion').call([]));
        c.docs.addAll(_classDocs(model.docComment));
        for (final variant in model.variants) {
          c.constructors.add(_redirectingFactory(variant, typeParameters));
        }
      }),
    ];

    for (final variant in model.variants) {
      specs.add(
        Class((c) {
          c
            ..name = '\$${variant.className}'
            ..annotations.add(refer('ZorphyValue').call([]))
            ..implements.add(_zorphyRef(rootName, typeParameters))
            ..types.addAll(typeParameters.map(refer));
          for (final field in variant.fields) {
            final docs = <String>[];
            final annotations = <Expression>[];
            // Same annotation-aware path a plain class field takes: the
            // concrete `final` declaration keeps any @JsonKey the freezed
            // factory parameter carried (never a @Default — that lives in
            // the constructor now).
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
            _constConstructor(variant.fields, preserveForm: true),
          );
        }),
      );
    }
    return specs;
  }
}
