import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

@freezed
class Account with _$Account {
  const factory Account({
    required String id,
    @Assert('loginCount >= 0', 'count must be non-negative')
    @Default(0)
    int loginCount,
  }) = _Account;
}
