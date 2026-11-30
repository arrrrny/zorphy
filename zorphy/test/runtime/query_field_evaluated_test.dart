import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  test('Field preserves its name and optional read/write accessors', () {
    final field = Field<_Entity, String>('name', _readName, _writeName);
    final entity = _Entity('before');

    expect(field.name, 'name');
    expect(field.getValue, isNotNull);
    expect(field.setValue, isNotNull);
    expect(field.getValue!(entity), 'before');
    expect(field.setValue!(entity, 'after'), const _Entity('after'));
    expect(entity.name, 'before');
  });

  test('Field accessors are optional', () {
    const field = Field<_Entity, String>('name');
    expect(field.name, 'name');
    expect(field.getValue, isNull);
    expect(field.setValue, isNull);
  });
}

final class _Entity {
  final String name;

  const _Entity(this.name);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is _Entity && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

String _readName(_Entity entity) => entity.name;

_Entity _writeName(_Entity entity, Object? value) => _Entity(value as String);
