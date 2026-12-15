part of '../intent_emitter.dart';

extension _IntentTypeHelpers on IntentEmitter {
  /// The type parameters of [node] and every node below it, in walk order,
  /// deduplicated by bare name.
  ///
  /// A descriptor routes a generic leaf, so it must name that leaf's type
  /// parameters too; the first declaration of a name wins.
  List<String> _subtreeTypeParameters(ZorphyNodeIr node) {
    final seen = <String>{};
    final parameters = <String>[];
    for (final current in _walk(node)) {
      for (final parameter in current.typeParameters) {
        if (seen.add(_bareTypeName(parameter))) parameters.add(parameter);
      }
    }
    return parameters;
  }

  /// A type parameter declaration's bare name (`T extends num` -> `T`).
  String _bareTypeName(String declaration) {
    final separator = declaration.indexOf(' extends ');
    return (separator == -1 ? declaration : declaration.substring(0, separator))
        .trim();
  }

  /// A type parameter declaration's bound, `Object?` when it declares none.
  String _typeParameterBound(String declaration) {
    final separator = declaration.indexOf(' extends ');
    return separator == -1
        ? 'Object?'
        : declaration.substring(separator + ' extends '.length).trim();
  }

  /// The type arguments a const registry field instantiates a generic
  /// descriptor with: each parameter's bound (a bound naming another parameter
  /// is replaced by `Object?`, since that parameter is not in scope there).
  String _registryTypeArguments(List<String> generics) {
    final names = {for (final generic in generics) _bareTypeName(generic)};
    return [
      for (final generic in generics)
        names.any(
              (name) =>
                  RegExp('\\b${RegExp.escape(name)}\\b')
                      .hasMatch(_typeParameterBound(generic)),
            )
            ? 'Object?'
            : _typeParameterBound(generic),
    ].join(', ');
  }
}
