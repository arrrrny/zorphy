part of 'mapping.dart';

/// Formats [specs] as one Dart library, formatted once.
String _emit(List<Spec> specs) {
  final library = Library((b) => b.body.addAll(specs));
  final raw = library.accept(DartEmitter(useNullSafetySyntax: true)).toString();
  return DartFormatter(languageVersion: DartFormatter.latestLanguageVersion)
      .format(raw);
}
