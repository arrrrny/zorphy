import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

///- A stored user.
/// Holds an id.
@freezed
class User with _$User {
  const factory User({required String id}) = _User;
}
