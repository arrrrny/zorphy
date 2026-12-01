@ExchangeableObject()
class Repo_ {
  ///Repository name.
  String name;

  Repo_({required this.name});

  ///Creates a repository, keeping the generic parameter and both comments.
  static Repo_ make<T>(@Deprecated('use value') T value) {
    // a line comment inside the preserved body
    /* a block comment inside the preserved body */
    return Repo_(name: '$value');
  }

  static Repo_ origin() => Repo_(name: 'origin');
}
