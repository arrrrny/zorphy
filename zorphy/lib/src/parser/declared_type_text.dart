// ignore_for_file: experimental_member_use

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Caches the parsed [CompilationUnit] per [LibraryFragment] so repeated
/// [declaredTypeText] calls on one library re-parse it once (issue #1593).
final _unitCache = Expando<CompilationUnit>();

String declaredTypeText(
  DartType type,
  Fragment fragment, {
  CompilationUnit Function(String content, String path)? parse,
}) {
  final display = type.getDisplayString();
  final library = fragment.libraryFragment;
  // Source recovery covers an `InvalidType` ANYWHERE in the type, not only at
  // the top level: a cross-library union used as a type argument
  // (`List<AppFailure>`) has a valid outer type whose argument is invalid, and
  // returning the display string would emit the invalid argument name and
  // produce code that does not compile (#351 review).
  //
  // A display string is only usable when the library can name every type it
  // mentions WITHOUT a prefix: `getDisplayString` drops the import prefix
  // (`p.CommandData` -> `CommandData`), and the generated part resolves names
  // against the declaration library's imports. Recover the written text when
  // the display spelling is not in scope there (arrrrny/zorphy#1287 review).
  if (!_containsInvalidType(type) && _isVisibleUnprefixed(type, library)) {
    return display;
  }
  if (library == null) return display;
  final source = library.source;
  final parsed = _unitCache[library] ??= (parse ?? _parseUnit)(
    source.contents.data,
    source.uri.toString(),
  );
  return _typeAt(parsed, fragment.offset) ?? display;
}

/// Parses library source into its [CompilationUnit] via the analyzer's
/// `parseString`. The default behind the optional `parse` seam, so the #1593
/// acceptance test can count real parseString invocations without stubbing
/// recovery.
CompilationUnit _parseUnit(String content, String path) =>
    parseString(content: content, path: path, throwIfDiagnostics: false).unit;

/// Whether every type in [type]'s tree is nameable from [library]'s scope
/// without an import prefix (the spelling [DartType.getDisplayString] uses).
bool _isVisibleUnprefixed(DartType type, LibraryFragment? library) {
  if (library == null) return true;
  final scope = library.scope;
  bool visible(DartType current) {
    final element = current.element;
    if (element is InterfaceElement) {
      final name = element.name;
      if (name != null &&
          !_namesDeclaration(scope.lookup(name).getter, element)) {
        return false;
      }
    }
    if (current is InterfaceType) {
      for (final argument in current.typeArguments) {
        if (!visible(argument)) return false;
      }
    } else if (current is RecordType) {
      // Recurse into record fields so a record holding a prefix-only or
      // invalid argument is not mistaken for visible (issue #1440).
      for (final field in current.positionalFields) {
        if (!visible(field.type)) return false;
      }
      for (final field in current.namedFields) {
        if (!visible(field.type)) return false;
      }
    } else if (current is FunctionType) {
      if (!visible(current.returnType)) return false;
      for (final parameter in current.formalParameters) {
        if (!visible(parameter.type)) return false;
      }
    }
    return true;
  }

  return visible(type);
}

/// Whether [found] is the declaration [target] names. The analyzer's
/// namespace views are not guaranteed to hand back the identical element
/// instance, so a match is also accepted on the library-qualified name.
bool _namesDeclaration(Element? found, InterfaceElement target) {
  if (found == null) return false;
  if (found == target) return true;
  return found.name == target.name && found.library?.uri == target.library.uri;
}

/// Whether [type] is, or transitively contains, an [InvalidType] — descending
/// through type arguments so a cross-library union used as an argument
/// (`List<AppFailure>`) is recovered from source too.
bool _containsInvalidType(DartType type) {
  if (type is InvalidType) return true;
  if (type is InterfaceType) {
    return type.typeArguments.any(_containsInvalidType);
  }
  if (type is RecordType) {
    // Recurse into record fields (issue #1440).
    return type.positionalFields.any(
          (field) => _containsInvalidType(field.type),
        ) ||
        type.namedFields.any((field) => _containsInvalidType(field.type));
  }
  if (type is FunctionType) {
    if (_containsInvalidType(type.returnType)) return true;
    return type.formalParameters.any(
      (parameter) => _containsInvalidType(parameter.type),
    );
  }
  return false;
}

String? _typeAt(CompilationUnit unit, int offset) {
  for (final declaration in unit.declarations) {
    final members = switch (declaration) {
      ClassDeclaration() => declaration.body.members,
      MixinDeclaration() => declaration.body.members,
      ExtensionDeclaration() => declaration.body.members,
      EnumDeclaration() => declaration.body.members,
      _ => const <ClassMember>[],
    };
    for (final member in members) {
      if (member is ConstructorDeclaration) {
        for (final parameter in member.parameters.parameters) {
          if (parameter.name?.offset == offset) {
            return parameter.type?.toSource();
          }
        }
      } else if (member is FieldDeclaration) {
        if (member.fields.variables.any(
          (variable) => variable.name.offset == offset,
        )) {
          return member.fields.type?.toSource();
        }
      } else if (member is MethodDeclaration && member.isGetter) {
        if (member.name.offset == offset) return member.returnType?.toSource();
      }
    }
  }
  return null;
}
