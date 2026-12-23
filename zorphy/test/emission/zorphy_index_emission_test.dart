// Issue #996: `@ZorphyIndex` declares indexes on an entity, and the generated
// descriptor exposes them. The IR is built directly (the emitters' golden
// tests do the same): the behavior under test is what the emitters wire from a
// node's declared indexes, not analyzer resolution.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _listing({
  List<String> principalKeyFields = const ['id'],
  List<ZorphyIndexIr> indexes = const [],
}) {
  return ZorphyNodeIr(
    className: r'$Listing',
    cleanName: 'Listing',
    archetype: ArchetypeKind.entity,
    isSealedRoot: true,
    isAbstractIntermediate: false,
    isConcreteLeaf: true,
    superTypes: const [],
    directSubTypes: const [],
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: 'listing',
    principalKeyFields: principalKeyFields,
    indexes: indexes,
    fields: const [
      ZorphyFieldIr(name: 'id', type: 'String'),
      ZorphyFieldIr(name: 'sellerId', type: 'String'),
      ZorphyFieldIr(name: 'channel', type: 'String'),
      ZorphyFieldIr(name: 'sku', type: 'String'),
      ZorphyFieldIr(name: 'current', type: r'$PriceCurrent'),
    ],
  );
}

String _compose(ZorphyNodeIr node) {
  final ir = PolymorphicIr(
    nodes: {node.className: node},
    roots: [node],
    diagnostics: const [],
  );
  return const ArchetypeComposer().compose(ir);
}

void main() {
  test('a declared index becomes a const on <Entity>Indexes', () {
    final emitted = _compose(
      _listing(
        indexes: const [
          ZorphyIndexIr(fields: ['sellerId', 'channel']),
          ZorphyIndexIr(fields: ['sellerId', 'sku'], unique: true),
        ],
      ),
    );
    expect(emitted, contains('abstract final class ListingIndexes {'));
    expect(
      emitted,
      contains('static const ZorphyIndex<Listing> sellerIdChannel ='),
    );
    expect(
      emitted,
      contains('static const ZorphyIndex<Listing> sellerIdSku ='),
    );
    expect(emitted, contains('fields: [sellerId, channel]'));
    expect(emitted, contains('unique: true'));
  });

  test('the descriptor exposes the indexes in declaration order', () {
    final emitted = _compose(
      _listing(
        indexes: const [
          ZorphyIndexIr(fields: ['sellerId', 'channel']),
          ZorphyIndexIr(fields: ['sku']),
        ],
      ),
    );
    expect(
      emitted,
      contains(
        'List<ZorphyIndex<Listing>> get indexes {\n'
        '    return ListingIndexes.all;\n'
        '  }',
      ),
    );
    expect(
      emitted,
      contains(
        'static const List<ZorphyIndex<Listing>> all = ['
        'sellerIdChannel, sku];',
      ),
    );
  });

  test('a declared index name wins over the joined field names', () {
    final emitted = _compose(
      _listing(
        indexes: const [
          ZorphyIndexIr(name: 'byChannel', fields: ['channel']),
        ],
      ),
    );
    expect(emitted, contains('static const ZorphyIndex<Listing> byChannel ='));
  });

  test('a reserved-word index name is prefixed so the member compiles', () {
    final emitted = _compose(
      _listing(
        indexes: const [
          ZorphyIndexIr(name: 'class', fields: ['channel']),
        ],
      ),
    );
    expect(emitted, contains('static const ZorphyIndex<Listing> _class ='));
    expect(
      emitted,
      isNot(contains('static const ZorphyIndex<Listing> class =')),
    );
  });

  test('an entity with no declared index answers an empty list', () {
    final emitted = _compose(_listing());
    expect(
      emitted,
      contains(
        'List<ZorphyIndex<Listing>> get indexes {\n'
        '    return const <ZorphyIndex<Listing>>[];\n'
        '  }',
      ),
    );
    expect(emitted, isNot(contains('abstract final class ListingIndexes')));
  });

  test('a nested path component emits a ZorphyField for the full pointer', () {
    final emitted = _compose(
      _listing(
        indexes: [
          ZorphyIndexIr(
            fields: const ['current.observedAtMillis'],
            pathSegments: {
              'current.observedAtMillis': [
                ZorphyIndexPathSegment(
                  name: 'current',
                  type: r'$PriceCurrent',
                  isNullable: false,
                ),
                ZorphyIndexPathSegment(
                  name: 'observedAtMillis',
                  type: 'int',
                  isNullable: false,
                ),
              ],
            },
          ),
        ],
      ),
    );
    expect(
      emitted,
      contains(
        'static const ZorphyIndex<Listing> '
        'currentObservedAtMillis =',
      ),
    );
    expect(emitted, contains("name: 'current.observedAtMillis',"));
    expect(emitted, contains("jsonKey: 'current.observedAtMillis',"));
    expect(emitted, contains("pointer: '/current/observedAtMillis',"));
    expect(emitted, contains('get: _getCurrentObservedAtMillis,'));
    expect(emitted, contains('set: _setCurrentObservedAtMillis,'));
    expect(emitted, contains('entity.current.observedAtMillis;'));
  });
}
