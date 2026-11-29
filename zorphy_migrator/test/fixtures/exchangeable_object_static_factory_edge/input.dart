@ExchangeableObject()
class Widget_ {
  ///Widget name.
  String name;

  Widget_({required this.name});

  static Widget_ get empty => Widget_(name: 'empty');

  @Deprecated('use make')
  static Widget_ make() => Widget_(name: 'made');

  static Widget_ withCallback(int decode(String text)) {
    return Widget_(name: decode('1'));
  }
}
