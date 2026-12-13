// Golden tests for ZRP-009 (arrrrny/zorphy#272): codec-parameterized
// `toWire` / `fromWire` on generic `@ZorphyValue` / `@ZorphyEntity` /
// `@ZorphyUnion` classes.
//
// A generic class `Foo<T, ...>` gets one codec parameter per type parameter,
// in declaration order:
//
//   * `toWire` takes an encoder per type parameter and routes every field
//     that mentions the parameter through it (a nullable `T?` passes `null`
//     through and never calls the encoder);
//   * `fromWire` is static, takes a decoder per type parameter (each decoder
//     consumes the field's raw map), and merges the decoder's violations with
//     the wrapper field violations into one `ZorphyBoundaryResult`.
//
// These assertions run against whitespace-stripped raw output — the technique
// `boundary_codec_golden_test.dart` uses, because a bare member list is not a
// library.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<String> principalKeyFields = const [],
}) {
  return ZorphyNodeIr(
    className: className,
    cleanName: className.replaceAll(r'$', ''),
    archetype: ArchetypeKind.value,
    isSealedRoot: superTypes.isEmpty,
    isAbstractIntermediate: false,
    isConcreteLeaf: true,
    superTypes: superTypes,
    directSubTypes: const [],
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: className.replaceAll(r'$', ''),
    principalKeyFields: principalKeyFields,
    replaySafe: null,
    isSyntheticLeaf: false,
    typeParameters: typeParameters,
  );
}

String _emit(List<Method> methods) => ZorphyEmitter().emitSpecs(methods);

String _compact(String source) => source.replaceAll(RegExp(r'\s+'), '');

void main() {
  group('golden: generic value — single type parameter', () {
    // `CreateParams<T>` with a `T data` field and a nullable `String? key`.
    late ZorphyNodeIr node;
    late Map<String, List<BoundaryField>> fields;

    setUp(() {
      node = _node(className: r'$CreateParams', typeParameters: ['T']);
      fields = {
        r'$CreateParams': const [
          BoundaryField(name: 'data', type: 'T'),
          BoundaryField(name: 'idempotencyKey', type: 'String?'),
        ],
      };
    });

    test('toWire takes one optional encoder per type parameter', () {
      final compact = _compact(
        _emit([const BoundaryCodecEmitter().toWire(node, fields)]),
      );
      expect(compact, contains('Map<String,Object?>toWire('));
      // The encoder's contract carries the recursion knobs, so a recursive
      // generic encode cannot reset the bound (issue #384). It is OPTIONAL:
      // the method satisfies both `ZorphyWireEncodable.toWire()` and its
      // bounded `ZorphyBoundedWireEncodable` override.
      expect(
        compact,
        contains(
          'Map<String,Object?>Function(Tvalue,{intdepth,intmaxDepth})?encodeT',
        ),
      );
      // The `T` field prefers the encoder and falls back to the value's own
      // wire form when it is an archetype (an unbounded `T` is not known to
      // implement `toWire`); the scalar is unchanged.
      expect(
        compact,
        contains(
          "map['data']=((){finalitem=this.data;finalencoder=encodeT;"
          'if(encoder!=null)returnencoder(item,depth:depth+1);'
          'finalObject?plain=item;if(plainisZorphyBoundedWireEncodable)returnplain.toWire(depth:depth+1);',
        ),
      );
      expect(compact, contains("map['idempotencyKey']=_idempotencyKey;"));
    });

    test(
      'fromWire is static, re-declares the type parameter, takes a decoder',
      () {
        final compact = _compact(
          _emit([const BoundaryCodecEmitter().fromWire(node, fields)]),
        );
        expect(
          compact,
          contains('staticZorphyBoundaryResult<CreateParams<T>>fromWire<T>('),
        );
        expect(
          compact,
          contains(
            'ZorphyBoundaryResult<T>Function(Map<String,Object?>raw,'
            '{ZorphyWireModemode,intdepth,intmaxDepth})decodeT',
          ),
        );
        // The decoder consumes the field's raw map and its violations merge.
        expect(
          compact,
          contains(
            'decodeT(map_data,mode:mode,depth:depth+1,maxDepth:maxDepth)',
          ),
        );
        expect(compact, contains("_boundaryPrefix(error.violations,'/data')"));
        expect(compact, contains('CreateParams.fromTrusted('));
      },
    );
  });

  group('golden: generic value — nullable T? passes null through', () {
    test('toWire guards the encoder behind a null check', () {
      final node = _node(className: r'$Maybe', typeParameters: ['T']);
      const fields = {
        r'$Maybe': [BoundaryField(name: 'value', type: 'T?')],
      };
      final compact = _compact(
        _emit([const BoundaryCodecEmitter().toWire(node, fields)]),
      );
      expect(compact, contains('final_value=this.value;'));
      expect(
        compact,
        contains(
          "if(_value!=null){map['value']=((){finalitem=_value;"
          'finalencoder=encodeT;'
          'if(encoder!=null)returnencoder(item,depth:depth+1);'
          'finalObject?plain=item;if(plainisZorphyBoundedWireEncodable)returnplain.toWire(depth:depth+1);',
        ),
      );
    });

    test('fromWire decodes a present nullable T and keeps null absent', () {
      final node = _node(className: r'$Maybe', typeParameters: ['T']);
      const fields = {
        r'$Maybe': [BoundaryField(name: 'value', type: 'T?')],
      };
      final compact = _compact(
        _emit([const BoundaryCodecEmitter().fromWire(node, fields)]),
      );
      // An absent nullable key is legal: decode only when present.
      expect(compact, contains('if(raw_value!=null){'));
      expect(
        compact,
        contains(
          'decodeT(map_value,mode:mode,depth:depth+1,maxDepth:maxDepth)',
        ),
      );
    });
  });

  group('golden: generic value — two type parameters', () {
    test('Pair<A, B> threads both codecs in declaration order', () {
      final node = _node(className: r'$Pair', typeParameters: ['A', 'B']);
      const fields = {
        r'$Pair': [
          BoundaryField(name: 'first', type: 'A'),
          BoundaryField(name: 'second', type: 'B'),
        ],
      };
      final toWire = _compact(
        _emit([const BoundaryCodecEmitter().toWire(node, fields)]),
      );
      expect(
        toWire,
        contains(
          'Map<String,Object?>Function(Avalue,{intdepth,intmaxDepth})?encodeA,'
          'Map<String,Object?>Function(Bvalue,{intdepth,intmaxDepth})?encodeB',
        ),
      );
      expect(
        toWire,
        contains(
          "map['first']=((){finalitem=this.first;finalencoder=encodeA;"
          'if(encoder!=null)returnencoder(item,depth:depth+1);'
          'finalObject?plain=item;if(plainisZorphyBoundedWireEncodable)returnplain.toWire(depth:depth+1);',
        ),
      );
      expect(
        toWire,
        contains(
          "map['second']=((){finalitem=this.second;finalencoder=encodeB;"
          'if(encoder!=null)returnencoder(item,depth:depth+1);'
          'finalObject?plain=item;if(plainisZorphyBoundedWireEncodable)returnplain.toWire(depth:depth+1);',
        ),
      );

      final fromWire = _compact(
        _emit([const BoundaryCodecEmitter().fromWire(node, fields)]),
      );
      expect(fromWire, contains('fromWire<A,B>('));
      expect(
        fromWire,
        contains(
          'decodeA(map_first,mode:mode,depth:depth+1,maxDepth:maxDepth)',
        ),
      );
      expect(
        fromWire,
        contains(
          'decodeB(map_second,mode:mode,depth:depth+1,maxDepth:maxDepth)',
        ),
      );
    });
  });

  group('golden: generic value — List<T> routes element-wise', () {
    test('a List<T> field maps the encoder over its elements', () {
      final node = _node(className: r'$Slice', typeParameters: ['T']);
      const fields = {
        r'$Slice': [BoundaryField(name: 'items', type: 'List<T>')],
      };
      final toWire = _compact(
        _emit([const BoundaryCodecEmitter().toWire(node, fields)]),
      );
      expect(
        toWire,
        contains(
          "map['items']=this.items.map((e)=>((){finalitem=e;"
          'finalencoder=encodeT;'
          'if(encoder!=null)returnencoder(item,depth:depth+1);'
          'finalObject?plain=item;if(plainisZorphyBoundedWireEncodable)returnplain.toWire(depth:depth+1);',
        ),
      );

      final fromWire = _compact(
        _emit([const BoundaryCodecEmitter().fromWire(node, fields)]),
      );
      // Each element decodes through the parameter decoder and re-paths under
      // the element pointer.
      expect(
        fromWire,
        contains(
          'decodeT(element_items,mode:mode,depth:depth+1,maxDepth:maxDepth)',
        ),
      );
      expect(fromWire, contains("path_items='/items'+'[\$i]'"));
    });
  });

  group('golden: generic value — unbounded codec is optional', () {
    test('an unbounded T encoder falls back to the archetype wire form', () {
      final node = _node(className: r'$Box', typeParameters: ['T']);
      const fields = {
        r'$Box': [BoundaryField(name: 'value', type: 'T')],
      };
      final toWire = _compact(
        _emit([const BoundaryCodecEmitter().toWire(node, fields)]),
      );
      // A `?` after the function type: the parameter is optional, because the
      // method satisfies `ZorphyBoundedWireEncodable.toWire()`.
      expect(
        toWire,
        contains('Function(Tvalue,{intdepth,intmaxDepth})?encodeT'),
      );
      // An unbounded `T` is not known to implement `toWire`, so the fallback
      // tests the runtime type before calling it.
      expect(
        toWire,
        contains(
          'finalObject?plain=item;if(plainisZorphyBoundedWireEncodable)returnplain.toWire(depth:depth+1);',
        ),
      );
    });
  });

  group('the configured recursion bound reaches fromWire', () {
    ZorphyNodeIr node() => _node(className: r'$Bounded');
    const fields = {
      r'$Bounded': [BoundaryField(name: 'id', type: 'String')],
    };

    test('a bounded codec emits its own maxDepth default', () {
      // The bound a hierarchy configures once is the SAME number decode and
      // encode must enforce; a second hardcoded 64 silently ignored it.
      final fromWire = _compact(
        _emit([
          const BoundaryCodecEmitter(maxDepth: 32).fromWire(node(), fields),
        ]),
      );
      expect(fromWire, contains('intmaxDepth=32'));
    });

    test('an unbounded codec keeps the pre-#384 default', () {
      final fromWire = _compact(
        _emit([const BoundaryCodecEmitter().fromWire(node(), fields)]),
      );
      expect(fromWire, contains('intmaxDepth=64'));
    });
  });

  group('golden: a nullable nested wire element decodes through its codec', () {
    final node = _node(className: r'$Order');
    const fields = {
      r'$Order': [
        BoundaryField(
          name: 'statuses',
          type: 'List<TaskStatus?>',
          wireElementTypes: {'TaskStatus'},
        ),
      ],
    };

    test('fromWire names the codec without the nullable suffix', () {
      final compact = _compact(
        _emit([const BoundaryCodecEmitter().fromWire(node, fields)]),
      );
      // The resolver records the `?`-stripped name; the element spelling
      // keeps `?`, so the lookup normalizes it and the static call drops it.
      expect(compact, contains('TaskStatus.fromWire(element_statuses,'));
      expect(compact, isNot(contains('TaskStatus?.fromWire')));
      expect(compact, isNot(contains('_boundaryAs<TaskStatus?>')));
      // A null entry is a genuine null, kept rather than dropped.
      expect(
        compact,
        contains(
          'if(list_statuses[i]==null){decoded_statuses.add(null);}else{',
        ),
      );
    });
  });

  group('golden: a nested Zorphy field decodes through its own codec', () {
    final node = _node(className: r'$Order');
    const fields = {
      r'$Order': [
        BoundaryField(
          name: 'status',
          type: 'TaskStatus',
          wireElementTypes: {'TaskStatus'},
        ),
        BoundaryField(name: 'title', type: 'String'),
      ],
    };

    test('fromWire calls the nested fromWire, not a reified cast', () {
      final compact = _compact(
        _emit([const BoundaryCodecEmitter().fromWire(node, fields)]),
      );
      expect(
        compact,
        contains(
          'TaskStatus.fromWire(map_status,mode:mode,depth:depth+1,'
          'maxDepth:maxDepth)',
        ),
      );
      expect(compact, isNot(contains('_boundaryAs<TaskStatus>')));
      // The plain scalar keeps its reified shape.
      expect(compact, contains('_boundaryAs<String>'));
    });
  });
}
