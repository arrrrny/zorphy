@ZorphyValue()
abstract class $AndroidResource {
  const $AndroidResource({required this.name, this.defType});

  ///Android resource name.
  final String name;

  ///Optional default resource type.
  final String? defType;

  /// Creates an AndroidResource_ preserving the old name in this comment.
  static AndroidResource id({required String name}) {
    final tag = 'tag: AndroidResource_';
    return AndroidResource(name: name, defType: "id");
  }
}
