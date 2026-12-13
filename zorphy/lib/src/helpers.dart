import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/common/classes.dart';

part 'helpers/type_text.dart';
part 'helpers/field_cast.dart';
part 'helpers/enum_names.dart';
part 'helpers/patch_class.dart';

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

      NameTypeClassComment? field;
      for (final candidate in allFields) {
        if (candidate.name == f.name) {
          field = candidate;
          break;
        }
      }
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
