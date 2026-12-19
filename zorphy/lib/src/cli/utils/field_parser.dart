/// Splits the comma-separated `--field` lists the CLI accepts.
///
/// A field list is `name:type[,name:type...]`, and a type can itself contain
/// commas (`Map<String, int>`, Dart 3 records `(double, double)`), so a comma
/// only separates fields when it is outside every type nesting.
library;

/// A malformed `--field` list: an unmatched or mismatched type delimiter.
class FieldListFormatException implements Exception {
  /// What was wrong, with the offending input quoted.
  final String message;

  const FieldListFormatException(this.message);

  @override
  String toString() => 'FieldListFormatException: $message';
}

const Map<String, String> _closers = {'<': '>', '(': ')', '[': ']', '{': '}'};

/// Splits a comma-separated field list, keeping commas nested in a type
/// construct (`Map<String, int>`, `(double, double)`, `void Function(int, int)`)
/// inside the field they belong to.
///
/// Tracks balanced nesting of `<>`, `()`, `[]` and `{}`; an unmatched or
/// mismatched delimiter throws a [FieldListFormatException] naming the
/// offending character and the input instead of silently mis-splitting.
List<String> parseFieldList(String input) {
  final stack = <String>[];
  final fields = <String>[];
  var current = '';

  for (final char in input.split('')) {
    final closer = _closers[char];
    if (closer != null) {
      stack.add(closer);
    } else if (char == '>' || char == ')' || char == ']' || char == '}') {
      if (stack.isEmpty) {
        throw FieldListFormatException(
          'Unmatched "$char" in field list: "$input"',
        );
      }
      final expected = stack.removeLast();
      if (expected != char) {
        throw FieldListFormatException(
          'Mismatched "$char" (expected "$expected") in field list: "$input"',
        );
      }
    }
    if (char == ',' && stack.isEmpty) {
      if (current.trim().isNotEmpty) {
        fields.add(current.trim());
      }
      current = '';
    } else {
      current += char;
    }
  }

  if (stack.isNotEmpty) {
    throw FieldListFormatException(
      'Unmatched opening delimiter (expected "${stack.last}") '
      'in field list: "$input"',
    );
  }

  if (current.trim().isNotEmpty) {
    fields.add(current.trim());
  }
  return fields;
}
