/// [source] with every run of whitespace collapsed to one space, so an
/// assertion pins the emitted tokens and not the formatter's line wrapping.
String flatSource(String source) => source.replaceAll(RegExp(r'\s+'), ' ');
