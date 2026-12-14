/// Patch-class emission for partial updates.
///
/// Part of `helpers.dart`; see the facade for the shared emission utilities.
part of '../helpers.dart';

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

  // The generated `<Name>Patch` class.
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
