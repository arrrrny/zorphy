part of '../polymorphic_ir.dart';

final class ZorphyUserMemberIr {
  /// The member's name (`from`, `describe`); `''` for an unnamed factory.
  final String name;

  /// Whether this is a body `factory` constructor (true) or a `static` method
  /// (false).
  final bool isFactory;

  /// The method's return type as source text (`String`), or `null` for a
  /// factory.
  final String? returnType;

  /// The method's type parameters as source text (`T extends num`), empty for
  /// a non-generic member.
  final List<String> typeParameters;

  /// The member's formal parameters, in declaration order.
  final List<ZorphyUserParamIr> parameters;

  /// The member's ORIGINAL body source text, `$Variant` references included —
  /// a block body WITHOUT its outer braces, or an expression body WITHOUT the
  /// leading `=>` / trailing `;`.
  final String bodySource;

  /// Whether the body was an expression body (`=> expr`) rather than a block
  /// (`{ ... }`).
  final bool bodyIsLambda;

  const ZorphyUserMemberIr({
    required this.name,
    required this.isFactory,
    required this.returnType,
    required this.typeParameters,
    required this.parameters,
    required this.bodySource,
    required this.bodyIsLambda,
  });

  @override
  String toString() => name;
}

/// One formal parameter of a [ZorphyUserMemberIr].
final class ZorphyUserParamIr {
  /// The parameter name.
  final String name;

  /// The declared type as source text (`String`, `StackTrace?`), or `null`
  /// when the parameter has no explicit type.
  final String? type;

  /// Whether the parameter is named (`{ ... }`).
  final bool isNamed;

  /// Whether a named parameter is required.
  final bool isRequired;

  /// Whether the parameter is an optional positional (`[ ... ]`).
  final bool isOptionalPositional;

  /// The default-value source text (`3`), or `null` when there is none.
  final String? defaultValue;

  /// Whether the parameter initializes a field directly (`this.x`), as
  /// opposed to a plain parameter an initializer list has to use.
  final bool isFieldFormal;

  /// Whether the parameter forwards to a superclass constructor (`super.x`).
  final bool isSuperFormal;

  const ZorphyUserParamIr({
    required this.name,
    required this.type,
    required this.isNamed,
    required this.isRequired,
    required this.isOptionalPositional,
    required this.defaultValue,
    this.isFieldFormal = false,
    this.isSuperFormal = false,
  });
}

/// One NAMED constructor declared on a value archetype's `$` spec (issue
/// #1169).
///
/// The generated concrete class already carries `fromTrusted` (the boundary
/// seam) and, when the spec declares a bare `const` unnamed constructor, that
/// one (#823). A named constructor is the author's convenience API
/// (`$Config.mockFirst()`, `$Config.liveVendure(...)`) and is mirrored here
/// with its whole declaration: parameter list, initializer list, redirect
/// target and documentation.
///
/// Only shapes the generated class can reproduce EXACTLY are carried: a body,
/// a `super` initializer, or a reference to a member the generated class does
/// not declare is refused by [HierarchyResolver], and the coverage/collision
/// checks are the emitter's.
final class ZorphyNamedConstructorIr {
  /// The constructor name, without the class (`mockFirst`).
  final String name;

  /// Whether this is a `factory` constructor (a redirect) rather than a
  /// generative one.
  final bool isFactory;

  /// Whether the declaration is `const`.
  final bool isConst;

  /// The formal parameters, in declaration order.
  final List<ZorphyUserParamIr> parameters;

  /// The initializer-list entries as source text (`endpoint = null`,
  /// `assert(cents > 0)`), in declaration order.
  final List<String> initializers;

  /// The redirect target as written (`$Config`, `$Config._`), or `null` for a
  /// generative constructor.
  final String? redirectTarget;

  /// The declaration's documentation comment lines, verbatim (`/// ...`).
  final List<String> documentation;

  const ZorphyNamedConstructorIr({
    required this.name,
    required this.isFactory,
    required this.isConst,
    required this.parameters,
    required this.initializers,
    required this.redirectTarget,
    required this.documentation,
  });

  @override
  String toString() => name;
}

/// Node-level reads over the user-member surface [ZorphyNodeIr] carries.
extension ZorphyNodeIrComputedMember on ZorphyNodeIr {
  /// Whether [name] is computed as a getter by this node or any ancestor.
  ///
  /// Emitters that assemble a node's effective payload (own fields first,
  /// then each ancestor's) use this to skip an ancestor's stored declaration
  /// of a name this node computes instead.
  bool isComputedMember(String name) {
    for (final getter in computedGetters) {
      if (getter.name == name) return true;
    }
    for (final ancestor in superTypes) {
      for (final getter in ancestor.computedGetters) {
        if (getter.name == name) return true;
      }
    }
    return false;
  }
}

/// One index DECLARED on an entity with `@ZorphyIndex` (issue #996).
///
/// [fields] is the ordered component list the annotation declared; [name] is
/// the declared override, `null` when the generator derives the joined field
/// names. [unique] is the annotation's tuple-uniqueness flag.
