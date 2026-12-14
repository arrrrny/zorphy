@ExchangeableObject()
class Widget_ {
  Widget_({required this.name});

  String name;

  @ExchangeableObjectProperty()
  final int weight = 0;

  Widget_ copy() => Widget_(name: name);

  static String describe(Widget_ widget) => widget.name;
}
