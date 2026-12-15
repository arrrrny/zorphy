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

  const ZorphyUserParamIr({
    required this.name,
    required this.type,
    required this.isNamed,
    required this.isRequired,
    required this.isOptionalPositional,
    required this.defaultValue,
  });
}

/// One index DECLARED on an entity with `@ZorphyIndex` (issue #996).
///
/// [fields] is the ordered component list the annotation declared; [name] is
/// the declared override, `null` when the generator derives the joined field
/// names. [unique] is the annotation's tuple-uniqueness flag.
