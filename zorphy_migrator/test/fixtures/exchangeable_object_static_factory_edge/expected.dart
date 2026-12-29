@ZorphyValue()
abstract class $Widget {
  const $Widget({required this.name});

  ///Widget name.
  final String name;

  static Widget get empty => Widget(name: 'empty');

  @Deprecated('use make')
  static Widget make() => Widget(name: 'made');

  static Widget withCallback(int Function(String text) decode) {
    return Widget(name: decode('1'));
  }
}
