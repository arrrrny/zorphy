@ZorphyValue()
abstract class $AndroidResource {
  const $AndroidResource({required this.name, this.defType});

  ///Android resource name.
  final String name;

  ///Optional default resource type.
  final String? defType;

  /// Creates an AndroidResource of type id.
  static AndroidResource id({required String name}) {
    return AndroidResource(name: name, defType: "id");
  }
}
