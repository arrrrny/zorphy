part of 'exchangeable_detector.dart';

FreezedClassModel _buildEnumModel(
  ClassDeclaration node,
  ResolvedUnitResult unit,
  LineInfo lineInfo,
  List<ManualItem> manual,
  String name,
  List<String> typeParams,
  List<ClassMember> members,
  String? doc,
) {
  final enumMembers = <String>[];
  final enumMemberDocs = <String?>[];
  final intValues = <int>[];

  // Wire mismatches do NOT block the enum conversion (names/order are
  // preserved; only the consumer glue needs hand attention), so they are
  // reported as informational items on the converted model.
  final informational = <ManualItem>[];

  for (final member in members) {
    if (member is! FieldDeclaration) continue;
    for (final variable in member.fields.variables) {
      if (!variable.isConst) continue;
      final memberName = variable.name.lexeme;
      enumMembers.add(memberName);
      enumMemberDocs.add(
        variable.documentationComment?.tokens.map((t) => t.lexeme).join('\n'),
      );

      final initializer = variable.initializer?.toSource() ?? '';
      final match = RegExp(r'_internal\(\s*([^)]+?)\s*\)')
          .firstMatch(initializer);
      final arg = match?.group(1)?.trim();
      if (arg == null) continue;
      final intValue = int.tryParse(arg);
      if (intValue != null) {
        intValues.add(intValue);
      } else if (arg.startsWith("'") || arg.startsWith('"')) {
        // String wire value — keep the member name; a differing wire
        // string needs hand glue in the entity's @JsonKey.
        if (arg != "'$memberName'" && arg != '"$memberName"') {
          informational.add(
            ManualItem(
              filePath: unit.path,
              line: lineInfo.getLocation(variable.offset).lineNumber,
              construct: '$name.$memberName',
              reason:
                  'enum wire value $arg differs from the member name — '
                  'string-wire glue by hand',
            ),
          );
        }
      }
    }
  }

  // int-wire enums: `.index` only matches the old `_value` when values are
  // exactly 0..n-1 in declaration order.
  if (intValues.isNotEmpty && !_isSequential(intValues)) {
    informational.add(
      ManualItem(
        filePath: unit.path,
        line: lineInfo.getLocation(node.offset).lineNumber,
        construct: name,
        reason:
            'enum int wire values ${intValues.join(', ')} are not '
            'sequential 0..n-1 — plain `.index` no longer matches the old '
            '_value; int-wire glue by hand',
      ),
    );
  }

  return FreezedClassModel(
    name: name,
    filePath: unit.path,
    typeParameters: typeParams,
    fields: const [],
    variants: const [],
    hasFromJson: false,
    hasToJson: false,
    isUnfreezed: false,
    manualItems: manual,
    informationalItems: informational,
    spanStart: node.offset,
    spanEnd: node.end,
    docComment: doc,
    dialect: ModelDialect.exchangeableEnum,
    enumMembers: enumMembers,
    enumMemberDocs: enumMemberDocs,
  );
}

bool _isSequential(List<int> values) {
  for (var i = 0; i < values.length; i++) {
    if (values[i] != i) return false;
  }
  return true;
}

/// Whether [body] contains no statements — `;` or an empty `{}` block.
bool _isEmptyBody(FunctionBody body) {
  if (body is EmptyFunctionBody) return true;
  if (body is BlockFunctionBody) return body.block.statements.isEmpty;
  return false;
}

/// Whether [body] contains only `assert(...)` statements — dev-time
/// invariant checks the zorphy generator cannot express. Such bodies add
/// no serialization surface, so they are dropped (informational) instead
/// of blocking the conversion.
bool _isAssertOnlyBody(FunctionBody body) {
  if (body is! BlockFunctionBody) return false;
  final statements = body.block.statements;
  if (statements.isEmpty) return false;
  return statements.every((s) => s is AssertStatement);
}

/// The declared type of a constructor parameter, resolved through its
/// element: for a `this.x` param the element already carries the field's
/// resolved type, so no source-level fallback is needed (and none would
/// ever run).
String? _paramType(FormalParameter param) {
  return param.declaredFragment?.element.type.getDisplayString();
}

/// Doc-comment source of the named variable in [decl], or `null`.
String? _fieldDoc(FieldDeclaration? decl, String name) {
  if (decl == null) return null;
  for (final variable in decl.fields.variables) {
    if (variable.name.lexeme != name) continue;
    return variable.documentationComment?.tokens
        .map((t) => t.lexeme)
        .join('\n');
  }
  return null;
}

/// Whether [member] is a static method whose (unqualified, `_`-stripped)
/// return type is the class's own name — i.e. a convenience factory the
/// zorphy generator re-emits on the generated concrete class.
bool _returnsOwnType(MethodDeclaration member, String name) {
  final returnType = member.returnType;
  if (returnType is! NamedType) return false;
  final typeName = returnType.name;
  if (typeName is PrefixedIdentifier) return false;
  return _stripSuffix(typeName.lexeme) == name;
}

/// Strips the fork's codegen `_` suffix: `NavigationAction_` →
/// `NavigationAction`. Names without a trailing underscore pass through
/// unchanged.
String _stripSuffix(String name) =>
    name.endsWith('_') ? name.substring(0, name.length - 1) : name;
