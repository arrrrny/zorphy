/// Type-text helpers: dollar stripping and nested-generic rewriting.
///
/// Part of `helpers.dart`; see the facade for the shared emission utilities.
part of '../helpers.dart';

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
