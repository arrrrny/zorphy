@ZorphyValue()
abstract class $Repo {
  ///Repository name.
  String get name;

  ///Creates a repository, keeping the generic parameter and both comments.
  static Repo make<T>(@Deprecated('use value') T value) {
    // a line comment inside the preserved body
    /* a block comment inside the preserved body */
    return Repo(name: '$value');
  }

  static Repo origin() => Repo(name: 'origin');
}
