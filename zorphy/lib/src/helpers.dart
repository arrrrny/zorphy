import 'package:dartx/dartx.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/common/classes.dart';

/// Deduplicates fields, prioritizing interface definitions first.
List<NameTypeClassComment> getDistinctFields(
  List<NameTypeClassComment> allFields,
  List<Interface> interfaces,
) {
  final allFieldsDistinct = <NameTypeClassComment>[];

  // Add interface fields first (deduplicate by name)
  for (var i in interfaces) {
    for (var f in i.fields) {
      // Skip if already added from another interface
      if (allFieldsDistinct.any((x) => x.name == f.name)) {
        continue;
      }

      final field = allFields.firstOrNullWhere((x) => x.name == f.name);
      if (field != null) {
        allFieldsDistinct.add(field);
      } else {
        allFieldsDistinct.add(
          NameTypeClassComment(f.name, f.type, i.interfaceName),
        );
      }
    }
  }

  // Add class fields that aren't in interfaces
  for (var f in allFields) {
    if (!allFieldsDistinct.any((x) => x.name == f.name)) {
      allFieldsDistinct.add(f);
    }
  }

  return allFieldsDistinct;
}

String replaceDollarTypesWithConcrete(String type) {
  // Handle outer nullability
  final isOuterNullable = type.endsWith('?');
  final baseType = isOuterNullable ? type.substring(0, type.length - 1) : type;

  // Recursively process nested generics
  String _processNestedType(String input) {
    // 1. If it's a generic type like List<...>, Map<...>, or Prefixed.Type<...>
    // First find the last top-level generic bracket pair
    final firstBracket = input.indexOf('<');
    final lastBracket = input.lastIndexOf('>');

    if (firstBracket != -1 && lastBracket > firstBracket) {
      final baseType = input.substring(0, firstBracket);
      final innerContent = input.substring(firstBracket + 1, lastBracket);

      // Split inner content by commas, but only at top level (not inside nested brackets)
      final arguments = <String>[];
      var bracketDepth = 0;
      var currentArgument = <String>[];

      for (var i = 0; i < innerContent.length; i++) {
        final char = innerContent[i];
        if (char == '<') {
          bracketDepth++;
          currentArgument.add(char);
        } else if (char == '>') {
          bracketDepth--;
          currentArgument.add(char);
        } else if (char == ',') {
          switch (bracketDepth) {
            case 0:
              arguments.add(currentArgument.join());
              currentArgument = <String>[];
              break;
            default:
              currentArgument.add(char);
          }
        } else {
          currentArgument.add(char);
        }
      }
      arguments.add(currentArgument.join());

      final processedArgs = arguments
          .map((arg) => _processNestedType(arg))
          .join(',');

      // Remove $ only from the base type name if it has a prefix
      final cleanedBase = baseType.contains('.')
          ? baseType.substring(0, baseType.lastIndexOf('.') + 1) +
                baseType
                    .substring(baseType.lastIndexOf('.') + 1)
                    .replaceAll('\$', '')
          : baseType.replaceAll('\$', '');

      return '$cleanedBase<$processedArgs>';
    }

    // 2. Simple types (potentially with prefix and nullability)
    final isNullable = input.endsWith('?');
    final base = isNullable ? input.substring(0, input.length - 1) : input;

    final cleanedBase = base.contains('.')
        ? base.substring(0, base.lastIndexOf('.') + 1) +
              base.substring(base.lastIndexOf('.') + 1).replaceAll('\$', '')
        : base.replaceAll('\$', '');

    return '$cleanedBase${isNullable ? '?' : ''}';
  }

  final result = _processNestedType(baseType);
  return '${result}${isOuterNullable ? '?' : ''}';
}

/// Parsed shape of a `List<Map<...>>` field type (issue #148): the
/// declared Map element type and whether the list itself is nullable.
class ListMapFieldType {
  final String elementType;
  final bool isNullable;
  const ListMapFieldType(this.elementType, this.isNullable);
}

/// Parses [type] (already dollar-stripped) as `List<Map<...>>` /
/// `List<Map<...>>?`. Returns null for any other shape.
///
/// Only these composite list fields need the checked element-wise
/// conversion: a hard list-level cast fails on raw JSON payloads, whose
/// list arrives as `List<dynamic>` with `Map<String, dynamic>` elements
/// (issue #148).
ListMapFieldType? parseListMapFieldType(String type) {
  var t = type.trim();
  final isNullable = t.endsWith('?');
  if (isNullable) t = t.substring(0, t.length - 1).trim();
  if (!t.startsWith('List<') || !t.endsWith('>')) return null;
  final element = t.substring('List<'.length, t.length - 1).trim();
  if (element != 'Map' && !element.startsWith('Map<')) return null;
  return ListMapFieldType(element, isNullable);
}

/// Emission for the cast applied when [expr] is assigned to a field of
/// type [fieldType].
///
/// For `List<Map<...>>` fields (issue #148) emits json_serializable's
/// checked element-wise conversion instead of a hard cast that throws a
/// TypeError on raw JSON payloads, in two layers:
///
/// - A fast path keeps the value when its runtime type already matches
///   the declared field type — the old hard cast's O(1),
///   identity-preserving behavior for the common typed call path.
/// - Otherwise each element is converted entry-wise to the declared Map
///   element type (`Map<K, V>.from`): decoded JSON entries are
///   `Map<String, dynamic>`, so a hard element cast
///   `e as Map<String, String>` throws even when every value already
///   carries the declared type. Entries with the declared runtime type
///   pass through untouched; non-convertible entries still fail with
///   the same TypeError class as the old cast.
///
/// Nullability is preserved: a nullable field still yields a
/// `List<Map<...>>?`-typed expression, but the false branch casts to the
/// NON-nullable `List<dynamic>` and uses plain `.` chains — the `is …?`
/// fast path already accepts null, so that branch is only reached when the
/// value is not null, and a `?.` there is `invalid_null_aware_operator`
/// (issue #209). Any other type keeps the plain hard cast.
String fieldCastExpression(String expr, String fieldType) {
  final listMap = parseListMapFieldType(fieldType);
  if (listMap == null) return '$expr as $fieldType';
  // The `is …?` fast path returns null for a null value on BOTH spellings,
  // so the conversion branch below is only ever reached with a non-null
  // receiver and must not carry a null-aware chain (issue #209).
  const outer = 'List<dynamic>';
  const chain = '.';
  final element = listMap.elementType;
  final elemExpr =
      'e is $element ? e : $element.from(e as Map<dynamic, dynamic>)';
  final checked =
      '($expr as $outer)$chain map((e) => $elemExpr)$chain toList()';
  // Parenthesized: the patch-merge arms embed this whole expression in
  // the THEN branch of another conditional, and a conditional must not
  // appear there unparenthesized.
  return '($expr is $fieldType ? $expr : $checked)';
}

/// Dart enum members that collide with the implicit enum members and cannot be
/// used as a constant name in an enum declaration (issue #313).
const Set<String> _reservedEnumMemberNames = {'values', 'index', 'name'};

/// Returns a safe enum member name for [fieldName], escaping names that would
/// collide with the implicit enum members (`values`, `index`, `name`).
String enumMemberName(String fieldName) {
  final base = fieldName.startsWith('_') ? fieldName.substring(1) : fieldName;
  return _reservedEnumMemberNames.contains(base) ? '${base}_' : base;
}

/// Generates abstract property declarations and optional copyWith factory.

String getEnumPropertyList(
  List<NameTypeClassComment> fields,
  String className,
) {
  if (fields.isEmpty) return '';

  final String classNameTrimmed = '${className.replaceAll("\$", "")}';
  final String enumName = '${classNameTrimmed}\$';

  final lines = <String>[];

  // Generate enum
  lines.add("enum $enumName {");
  lines.add(fields.map((e) => enumMemberName(e.name)).join(","));
  lines.add("}");
  lines.add('');
  return lines.join('\n');
}

/// Generates a Patch class for partial updates.
String getPatchClass(
  List<NameTypeClassComment> fields,
  String className,
  List<String> knownClasses, [
  List<String> genericTypeNames = const [],
]) {
  final String classNameTrimmed = '${className.replaceAll("\$", "")}';
  final String enumName = '${classNameTrimmed}\$';

  final lines = <String>[];

  // Add Patch<T> implementation
  lines.add(
    "class ${classNameTrimmed}Patch extends PatchBase<$classNameTrimmed, $enumName> {",
  );
  lines.add('');

  lines.add("  $classNameTrimmed applyTo($classNameTrimmed entity) {");
  lines.add("    return entity.patchWith$classNameTrimmed(this);");
  lines.add("  }");
  lines.add('');

  if (fields.isEmpty) {
    // Fieldless class (e.g. an empty explicit subtype): emit a minimal
    // patch class — changeTo extensions on sibling subtypes reference it.
    // PatchBase's type parameters are used covariantly, so a shared
    // placeholder enum keeps the generic signature satisfied.
    lines.add('}');
    lines.add('');
    lines.add('/// Placeholder field enum for fieldless [$classNameTrimmed].');
    lines.add('enum $enumName { none }');
    return lines.join('\n');
  }

  final escapedFields = fields.where((field) {
    final base = field.name.startsWith('_')
        ? field.name.substring(1)
        : field.name;
    return _reservedEnumMemberNames.contains(base);
  }).toList();

  if (escapedFields.isNotEmpty) {
    lines.add('  @override');
    lines.add('  String wireNameFor($enumName key) {');
    lines.add('    switch (key) {');
    for (final field in escapedFields) {
      final base = field.name.startsWith('_')
          ? field.name.substring(1)
          : field.name;
      final member = enumMemberName(field.name);
      lines.add('      case $enumName.$member:');
      lines.add("        return '$base';");
    }
    lines.add('    }');
    lines.add('    return key.name;');
    lines.add('  }');
    lines.add('');
  }

  // Generate with methods
  for (var field in fields) {
    final name = field.name.startsWith("_")
        ? field.name.substring(1)
        : field.name;
    var baseType = field.type ?? "dynamic";
    baseType = baseType.replaceAll('\$', '');
    final capitalizedName =
        name.substring(0, 1).toUpperCase() + name.substring(1);

    final cleanBaseType = baseType.replaceAll("?", "");
    final isGenericType =
        genericTypeNames.contains(cleanBaseType) ||
        baseType.contains('<') &&
            genericTypeNames.any((g) => baseType.contains(g));

    final parameterType = isGenericType
        ? 'dynamic'
        : ((baseType.endsWith('?') ||
                  baseType == 'dynamic' ||
                  baseType.startsWith('dynamic<') ||
                  baseType.startsWith('dynamic '))
              ? baseType
              : "$baseType?");

    lines.add(
      "  ${classNameTrimmed}Patch with$capitalizedName($parameterType value) {",
    );
    lines.add("    patchMap[$enumName.${enumMemberName(name)}] = value;");
    lines.add("    return this;");
    lines.add("  }");
    lines.add('');

    // Generate cross-file nested patch methods for Zorphy types
    final fieldType = field.type ?? "";
    final fieldTypeWithoutDollars = fieldType.replaceAll('\$', '');
    final innerType = fieldTypeWithoutDollars.replaceAll("?", "");

    // Check if this is a Zorphy type (starts with $ and not a generic)
    bool isKnownClassType(String type, bool isEnum) {
      if (isEnum) return false;
      if (type.contains('Function')) {
        return false; // Function types are not Zorphy types
      }
      if (type.startsWith("\$")) return true;
      if (knownClasses.any((k) => type == k)) return true;

      // Only treat it as a Zorphy type if it's NOT a primitive AND it's NOT a generic
      // AND it's NOT an enum (usually enums don't have $ prefix)
      // Since we don't have full type info for cross-file types, we use the $ prefix
      // as the primary indicator for Zorphy entities.
      return false;
    }

    final isZorphyType =
        isKnownClassType(innerType, field.isEnum) ||
        (() {
          final match = RegExp(r'^List<(.+)>$').firstMatch(innerType);
          return match != null && isKnownClassType(match.group(1) ?? "", false);
        }()) ||
        (() {
          final match = RegExp(r'^Map<(.+), (.+)>$').firstMatch(innerType);
          return match != null && isKnownClassType(match.group(2) ?? "", false);
        }());

    if (isZorphyType && !isGenericType) {
      // Handle List types
      if (innerType.startsWith("List<")) {
        final listMatch = RegExp(r'^List<(.+)>$').firstMatch(innerType);
        if (listMatch != null) {
          final elementType = listMatch.group(1) ?? "";
          final elementTypeWithoutDollars = elementType.replaceAll('\$', '');
          final elementTypeIsZorphy =
              elementType.startsWith("\$") ||
              isKnownClassType(elementTypeWithoutDollars, false);
          // Don't generate updateAt for abstract classes ($$) as they don't have Patch classes
          // Check the original field type to see if it had $$
          final isAbstractType = fieldType.contains("\$\$");
          if (elementTypeIsZorphy && !isAbstractType) {
            final elementPatchType = elementTypeWithoutDollars + "Patch";
            lines.add(
              "  ${classNameTrimmed}Patch update${capitalizedName}At(int index, $elementPatchType Function($elementPatchType) patch) {",
            );
            lines.add(
              "    patchMap[$enumName.${enumMemberName(name)}] = (List<dynamic> list) {",
            );
            lines.add(
              "      var updatedList = List<$elementTypeWithoutDollars>.from(list);",
            );
            lines.add("      if (index >= 0 && index < updatedList.length) {");
            lines.add(
              "        updatedList[index] = patch($elementPatchType()).applyTo(updatedList[index]);",
            );
            lines.add("      }");
            lines.add("      return updatedList;");
            lines.add("    };");
            lines.add("    return this;");
            lines.add("  }");
            lines.add('');
          }
        }
      }
      // Handle Map types
      else if (innerType.startsWith("Map<")) {
        final mapMatch = RegExp(r'^Map<(.+), (.+)>$').firstMatch(innerType);
        if (mapMatch != null) {
          final keyType = mapMatch.group(1) ?? "";
          final valueType = mapMatch.group(2) ?? "";
          final valueTypeWithoutDollars = valueType.replaceAll('\$', '');
          final valueTypeIsZorphy =
              valueType.startsWith("\$") ||
              isKnownClassType(valueTypeWithoutDollars, false);
          if (valueTypeIsZorphy) {
            final valuePatchType = valueTypeWithoutDollars + "Patch";
            lines.add(
              "  ${classNameTrimmed}Patch update${capitalizedName}Value($keyType key, $valuePatchType Function($valuePatchType) patch) {",
            );
            lines.add(
              "    patchMap[$enumName.${enumMemberName(name)}] = (Map<dynamic, dynamic> map) {",
            );
            lines.add("      var updatedMap = Map.from(map);");
            lines.add("      if (updatedMap.containsKey(key)) {");
            lines.add(
              "        updatedMap[key] = patch($valuePatchType()).applyTo(updatedMap[key] as ${valueTypeWithoutDollars.replaceAll("?", "")});",
            );
            lines.add("      }");
            lines.add("      return updatedMap;");
            lines.add("    };");
            lines.add("    return this;");
            lines.add("  }");
            lines.add('');
          }
        }
      }
      // Handle single object types (nullable and non-nullable)
      else {
        // Don't generate patch methods for abstract/sealed types (starting with $$)
        // as they don't have concrete Patch classes we can instantiate
        if (fieldType.trim().startsWith(r'$$')) {
          continue;
        }

        final patchType = innerType + "Patch";
        // with{CapitalizedName}Patch method for direct patch application
        lines.add(
          "  ${classNameTrimmed}Patch with${capitalizedName}Patch($patchType patch) {",
        );
        lines.add("    patchMap[$enumName.${enumMemberName(name)}] = patch;");
        lines.add("    return this;");
        lines.add("  }");
        lines.add('');

        // with{CapitalizedName}PatchFunc method for function-based patching
        final funcParamType = "$patchType Function($patchType)";
        lines.add(
          "  ${classNameTrimmed}Patch with${capitalizedName}PatchFunc($funcParamType patch) {",
        );
        lines.add(
          "    patchMap[$enumName.${enumMemberName(name)}] = (dynamic current) {",
        );
        lines.add("      var currentPatch = $patchType();");
        lines.add(
          "      return patch(currentPatch).applyTo(current as ${innerType.replaceAll("?", "")});",
        );
        lines.add("    };");
        lines.add("    return this;");
        lines.add("  }");
        lines.add('');
      }
    }
  }

  lines.add("}");

  return lines.join('\n');
}
