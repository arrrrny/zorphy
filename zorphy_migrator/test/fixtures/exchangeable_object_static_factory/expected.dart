@ZorphyValue()
abstract class $AndroidResource {
  const $AndroidResource({required this.name, this.defType, this.defPackage});

  ///Android resource name.
  final String name;

  ///Optional default resource type.
  final String? defType;

  ///Optional default package to find.
  final String? defPackage;

  static AndroidResource id({required String name, String? defPackage}) {
    final myAndroidResource_ = 'test';
    return AndroidResource(name: name, defType: "id", defPackage: defPackage);
  }

  static AndroidResource layout({required String name, String? defPackage}) {
    return AndroidResource(
      name: name,
      defType: "layout",
      defPackage: defPackage,
    );
  }
}
