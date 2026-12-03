// specs/440 row 42: survivor pins for `lib/src/emission/boundary_codec_emitter.dart`.
//
// The sweep-1 census (70/242 undetected) grouped into: member-list assembly,
// generic fail-closed gating, exact emitted-code strings (guards, loops,
// helper bodies), classification decisions, and the helper-selection seams.
// All assertions are string pins over the EMITTED source — the emitter is a
// code producer, so a mutant must change the produced text; the behavioral
// layer lives in `hierarchical_from_wire_test.dart`.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  bool isSealedRoot = false,
  bool leaf = true,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<String> typeParameters = const [],
  ZorphyNodeIr? root,
  String discriminatorKey = 'kind',
  String? discriminatorValue,
}) {
  return ZorphyNodeIr(
    className: className,
    cleanName: className.replaceAll(r'$', ''),
    archetype: ArchetypeKind.entity,
    isSealedRoot: isSealedRoot,
    isAbstractIntermediate: superTypes.isNotEmpty && children.isNotEmpty,
    isConcreteLeaf: leaf,
    superTypes: superTypes,
    directSubTypes: children,
    allConcreteLeaves: const [],
    discriminatorKey: discriminatorKey,
    discriminatorValue: discriminatorValue ?? className.replaceAll(r'$', ''),
    typeParameters: typeParameters,
    root: root,
  );
}

String _emit(List<Method> methods) => ZorphyEmitter().emitSpecs(methods);

String _compact(String source) => source.replaceAll(RegExp(r'\s+'), '');

List<String> _names(List<Method> methods) => [
  for (final m in methods) m.name ?? '',
];

final Map<String, List<BoundaryField>> _noFields = const {};

void main() {
  final bag = _node(className: 'Bag');
  final bagFields = {
    'Bag': const [
      BoundaryField(name: 'id', type: 'String'),
      BoundaryField(name: 'note', type: 'String?'),
      BoundaryField(name: 'lead', type: 'Child'),
      BoundaryField(name: 'kids', type: 'List<Child>'),
      BoundaryField(name: 'dates', type: 'List<DateTime>'),
      BoundaryField(name: 'nums', type: 'List<double>'),
      BoundaryField(name: 'tags', type: 'List<String>'),
      BoundaryField(name: 'nicks', type: 'List<String?>'),
      BoundaryField(name: 'prefs', type: 'Map<String, dynamic>'),
      BoundaryField(name: 'meta', type: 'Map<String, int>'),
      BoundaryField(
        name: 'tiers',
        type: 'List<Tier>',
        enumElementTypes: {'Tier'},
      ),
      BoundaryField(name: 'nested', type: 'Map<String, Map<String, int>>'),
      BoundaryField(name: 'weird', type: 'MapKeys<String, int>'),
    ],
  };
  const known = {'Child'};
  final fromWire = _emit([
    const BoundaryCodecEmitter().fromWire(
      bag,
      bagFields,
      additionalNodes: known,
    ),
  ]);
  final compactFrom = _compact(fromWire);

  group('member-list assembly', () {
    test('emitCodec returns exactly fromWire then toWire (row 42 :387)', () {
      expect(
        _names(const BoundaryCodecEmitter().emitCodec(bag, _noFields)),
        equals(['fromWire', 'toWire']),
      );
    });

    test('emitJsonAliases appends both aliases for a plain node (:455)', () {
      expect(
        _names(const BoundaryCodecEmitter().emitJsonAliases(bag, _noFields)),
        equals(['fromWire', 'toWire', 'fromJson', 'toJson']),
      );
    });

    test('emitJsonAliases skips the aliases for a generic node', () {
      final gen = _node(className: 'Gen', typeParameters: ['T']);
      expect(
        _names(const BoundaryCodecEmitter().emitJsonAliases(gen, _noFields)),
        equals(['fromWire', 'toWire']),
      );
    });

    test('fromJson aliases the strict fromWire, not the class name (:444)', () {
      final method = const BoundaryCodecEmitter().fromJson(bag, _noFields);
      expect(method, isNotNull);
      expect(_compact(_emit([method!])), contains('returnBag.fromWire(json);'));
    });

    test('helperSpecs emits the full shared helper set in order (:468)', () {
      expect(
        _names(BoundaryCodecEmitter.helperSpecs()),
        equals([
          '_boundaryDescribe',
          '_boundaryPrefix',
          '_boundaryAs',
          '_boundaryObject',
          '_boundaryList',
          '_boundaryDouble',
          '_boundaryDateTime',
        ]),
      );
    });
  });

  group('generic fail-closed gating (:215/:325)', () {
    final genericDispatch = _node(
      className: 'Box',
      isSealedRoot: true,
      leaf: false,
      typeParameters: ['T'],
      children: [_node(className: 'SmallBox', discriminatorValue: 'small')],
    );

    test('a generic DISPATCH node emits no decoder parameter in fromWire', () {
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(genericDispatch, _noFields),
      ]);
      expect(
        _compact(source),
        contains('staticZorphyBoundaryResult<Box>fromWire('),
      );
      expect(source, isNot(contains('decodeT')));
    });

    test('a generic DISPATCH node emits no encoder parameter in toWire', () {
      final source = _emit([
        const BoundaryCodecEmitter().toWire(genericDispatch, _noFields),
      ]);
      expect(source, isNot(contains('encodeT')));
      expect(_compact(source), contains('Map<String,Object?>toWire('));
    });
  });

  group('generic leaf codec parameters', () {
    test('re-declares the type parameter WITH its bound (:1459)', () {
      final wrap = _node(className: 'Wrap', typeParameters: ['T extends num']);
      final fields = {
        'Wrap': const [BoundaryField(name: 'value', type: 'T')],
      };
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(wrap, fields),
      ]);
      expect(source, contains('T extends num'));
      expect(source, contains('decodeT'));
      expect(_compact(source), contains('ZorphyBoundaryResult<Wrap<T>>'));
    });
  });

  group('emitted decode preamble', () {
    test('the depth guard keeps its exact violation text (:697/:698)', () {
      expect(
        fromWire,
        contains(
          r"""if (depth > maxDepth) { return BoundaryErr<Bag>(targetType: 'Bag', violations: <FieldViolation>[FieldViolation(path: '', expected: 'depth <= $maxDepth', actual: 'depth $depth', code: 'max_depth_exceeded')]); }""",
        ),
      );
    });

    test('the strict unknown-key loop is emitted whole (:713/:714)', () {
      expect(compactFrom, contains('if(mode==ZorphyWireMode.strict){'));
      expect(compactFrom, contains('for(finalkeyinrawMap.keys){'));
      expect(compactFrom, contains(r"""if(!<String>{'id','note','lead'"""));
    });

    test('the unknown-key pointer keeps its RFC-6901 prefix (:721)', () {
      expect(
        fromWire,
        contains(
          r"path: '/${ZorphyPatchWire.pointerToken(key)}', "
          r"expected: 'a declared field', actual: 'unknown key', ",
        ),
      );
    });
  });

  group('field decode shapes', () {
    test('non-nullable simple fields decode in one final (:781)', () {
      expect(
        compactFrom,
        contains(
          r"finalString?_id=_boundaryAs<String>(raw_id,'/id',violations);",
        ),
      );
    });

    test('nullable simple fields declare, guard, then assign (:781)', () {
      expect(compactFrom, contains('String?_note;'));
      expect(compactFrom, contains('if(raw_note!=null){'));
      expect(compactFrom, isNot(contains('finalString?_note=_boundaryAs')));
    });

    test('a nested node field guards the map local (:885/:902)', () {
      expect(
        compactFrom,
        contains(
          r"finalmap_lead=_boundaryObject(raw_lead,'/lead',violations);",
        ),
      );
      expect(compactFrom, contains('if(map_lead!=null){'));
      expect(
        compactFrom,
        contains(
          'Child.fromWire(map_lead,mode:mode,depth:depth+1,maxDepth:maxDepth).fold(',
        ),
      );
    });

    test('a list field guards the list local (:934)', () {
      expect(
        compactFrom,
        contains(r"finallist_tags=_boundaryList(raw_tags,'/tags',violations);"),
      );
      expect(compactFrom, contains('if(list_tags!=null){'));
    });

    test('a map field guards the map local (:972)', () {
      expect(
        compactFrom,
        contains(
          r"finalmap_meta=_boundaryObject(raw_meta,'/meta',violations);",
        ),
      );
      expect(compactFrom, contains('if(map_meta!=null){'));
      expect(compactFrom, contains('finaldecoded_meta=<String,int>{};'));
    });
  });

  group('element decode bodies', () {
    test('scalar elements reify the is-test helper (:1088/:1093)', () {
      expect(
        compactFrom,
        contains(
          r"finalelement_tags=_boundaryAs<String>(list_tags[i],path_tags,violations);",
        ),
      );
      expect(
        compactFrom,
        contains('if(element_tags!=null){decoded_tags.add(element_tags);}'),
      );
    });

    test('dateTime elements decode through _boundaryDateTime (:1073)', () {
      expect(
        compactFrom,
        contains(
          r'finalelement_dates=_boundaryDateTime(list_dates[i],path_dates,violations);',
        ),
      );
      expect(
        compactFrom,
        contains('if(element_dates!=null){decoded_dates.add(element_dates);}'),
      );
    });

    test('number elements widen through _boundaryDouble (:1081)', () {
      expect(
        compactFrom,
        contains(
          r'finalelement_nums=_boundaryDouble(list_nums[i],path_nums,violations);',
        ),
      );
      expect(
        compactFrom,
        contains('if(element_nums!=null){decoded_nums.add(element_nums);}'),
      );
    });

    test('enum elements decode by name (:1098/:1104)', () {
      expect(
        compactFrom,
        contains(
          'finalelement_tiers=ZorphyPatchWire.enumByName<Tier>('
          'Tier.values,list_tiers[i],path_tiers,violations);',
        ),
      );
      expect(
        compactFrom,
        contains('if(element_tiers!=null){decoded_tiers.add(element_tiers);}'),
      );
    });

    test('node elements fold WITHOUT the trailing semicolon (:1051)', () {
      expect(
        compactFrom,
        contains(
          'Child.fromWire(element_kids,mode:mode,depth:depth+1,'
          'maxDepth:maxDepth).fold((value)=>decoded_kids.add(value),',
        ),
      );
    });

    test('nullable elements keep a wire null (:1121/:1125)', () {
      expect(
        compactFrom,
        contains('if(list_nicks[i]==null){decoded_nicks.add(null);}else{'),
      );
    });

    test('dynamic map values keep a wire null (:1121/:1125)', () {
      expect(
        compactFrom,
        contains(
          'if(map_prefs[entry.key]==null){decoded_prefs[entry.key]=null;}else{',
        ),
      );
    });

    test('non-nullable elements are NOT null-wrapped', () {
      expect(compactFrom, isNot(contains('if(list_tags[i]==null)')));
    });
  });

  group('generic codec decode paths', () {
    final gen = _node(className: 'Gen', typeParameters: ['T']);
    final genFields = {
      'Gen': const [
        BoundaryField(name: 'value', type: 'T'),
        BoundaryField(name: 'xs', type: 'List<T>'),
      ],
    };
    final genSource = _emit([
      const BoundaryCodecEmitter().fromWire(gen, genFields),
    ]);
    final genCompact = _compact(genSource);

    test('a T field routes through the decoder under a map guard (:885)', () {
      expect(
        genCompact,
        contains(
          r"finalmap_value=_boundaryObject(raw_value,'/value',violations);",
        ),
      );
      expect(genCompact, contains('if(map_value!=null){'));
      expect(
        genCompact,
        contains(
          'decodeT(map_value,mode:mode,depth:depth+1,maxDepth:maxDepth).fold(',
        ),
      );
    });

    test('List<T> elements fold WITHOUT the trailing semicolon (:1025)', () {
      expect(genCompact, contains('if(element_xs!=null){'));
      expect(
        genCompact,
        contains(
          'decodeT(element_xs,mode:mode,depth:depth+1,maxDepth:maxDepth)'
          '.fold((value)=>decoded_xs.add(value),',
        ),
      );
    });
  });

  group('classification decisions (:1372 and friends)', () {
    test('a Map-like name that is not Map< stays a scalar', () {
      expect(
        compactFrom,
        contains(
          r"finalMapKeys<String,int>?_weird=_boundaryAs<MapKeys<String,int>>("
          r"raw_weird,'/weird',violations);",
        ),
      );
    });

    test(
      'nested map arguments split at TOP-LEVEL commas only (:1489/:1490)',
      () {
        expect(
          compactFrom,
          contains('finaldecoded_nested=<String,Map<String,int>>{};'),
        );
      },
    );

    test('the dispatch error lists the accepted tags joined ", " (:587)', () {
      final root = _node(
        className: 'Notification',
        isSealedRoot: true,
        leaf: false,
        children: [
          _node(className: 'OrderNotification', discriminatorValue: 'order'),
          _node(className: 'PriceDrop', discriminatorValue: 'price_drop'),
        ],
      );
      expect(
        _emit([const BoundaryCodecEmitter().fromWire(root, _noFields)]),
        contains("expected: 'String (one of: order, price_drop)',"),
      );
    });
  });

  group('helper selection seams', () {
    test('the classify arguments are NOT swapped (:512)', () {
      // A node NAMED like a wire type: correct classification checks the type
      // parameters (empty here) before the scalar fallback, so `when` is a
      // dateTime. Swapping `known`/`typeParams` would misread the node's own
      // name as a type parameter and route the field through the codec
      // parameter helpers instead.
      final selfTyped = _node(className: 'DateTime');
      final names = _names(
        BoundaryCodecEmitter.usedHelperSpecs(
          [selfTyped],
          const {
            'DateTime': [BoundaryField(name: 'when', type: 'DateTime')],
          },
        ),
      );
      expect(names, contains('_boundaryDateTime'));
      expect(names, isNot(contains('_boundaryPrefix')));
    });

    test('map element shapes are recorded only for map/list fields (:516)', () {
      final holder = _node(className: 'Mapholder');
      final names = _names(
        BoundaryCodecEmitter.usedHelperSpecs(
          [holder],
          const {
            'Mapholder': [
              BoundaryField(name: 'meta', type: 'Map<String, double>'),
            ],
          },
        ),
      );
      // `meta: Map<String,double>` puts `number` into the ELEMENT shapes,
      // which selects `_boundaryDouble`; a flipped `== map` would drop it.
      expect(names, contains('_boundaryDouble'));
    });

    test('element lists pull in _boundaryAs without a scalar field (:538)', () {
      final holder = _node(className: 'Holder');
      final names = _names(
        BoundaryCodecEmitter.usedHelperSpecs(
          [holder],
          const {
            'Holder': [
              BoundaryField(name: 'groups', type: 'Map<String, List<String>>'),
            ],
          },
        ),
      );
      expect(names, contains('_boundaryAs'));
    });

    test('a T field selects the codec helpers, not the is-test helper', () {
      final names = _names(
        BoundaryCodecEmitter.usedHelperSpecs(
          [
            _node(className: 'Gen', typeParameters: ['T']),
          ],
          const {
            'Gen': [BoundaryField(name: 'value', type: 'T')],
          },
        ),
      );
      expect(
        names,
        equals(['_boundaryDescribe', '_boundaryPrefix', '_boundaryObject']),
      );
    });
  });

  group('toWire encode side', () {
    test(
      'without a bound the guard is absent and depth self-increments (:1148)',
      () {
        final source = _emit([
          const BoundaryCodecEmitter().toWire(
            _node(className: 'Parent'),
            const {
              'Parent': [BoundaryField(name: 'lead', type: 'Child')],
            },
            additionalNodes: known,
          ),
        ]);
        expect(source, isNot(contains('throw StateError')));
        expect(
          _compact(source),
          contains("map['lead']=this.lead.toWire(depth:depth+1);"),
        );
      },
    );

    test('with a bound the StateError guard and args appear (:1148/:1295)', () {
      final source = _emit([
        const BoundaryCodecEmitter(maxDepth: 5).toWire(
          _node(className: 'Parent'),
          const {
            'Parent': [BoundaryField(name: 'lead', type: 'Child')],
          },
          additionalNodes: known,
        ),
      ]);
      expect(
        _compact(source),
        contains(
          r"if(depth>maxDepth){throwStateError('max_depth_exceeded:depth$depth"
          r">maxDepth5whileencodingParent'",
        ),
      );
      expect(
        _compact(source),
        contains(
          "map['lead']=this.lead.toWire(depth:depth+1,maxDepth:maxDepth);",
        ),
      );
    });

    test(
      'a nullable field binds, guards, and writes the map (:1032 family)',
      () {
        final source = _emit([
          const BoundaryCodecEmitter().toWire(
            _node(className: 'Holder'),
            const {
              'Holder': [BoundaryField(name: 'note', type: 'String?')],
            },
          ),
        ]);
        expect(_compact(source), contains('final_note=this.note;'));
        expect(
          _compact(source),
          contains("if(_note!=null){map['note']=_note;}"),
        );
      },
    );

    test('a hierarchy leaf stamps its discriminator map', () {
      final leaf = _node(
        className: 'Order',
        discriminatorValue: 'order',
        superTypes: [_node(className: 'Root', isSealedRoot: true, leaf: false)],
      );
      final source = _emit([
        const BoundaryCodecEmitter().toWire(leaf, _noFields),
      ]);
      expect(
        _compact(source),
        contains("finalmap=<String,Object?>{'kind':'order'};"),
      );
    });
  });

  group('wireExpression seam', () {
    const seam = BoundaryCodecEmitter();

    test('non-nullable fields stay unguarded (:1210)', () {
      expect(
        seam.wireExpression(const BoundaryField(name: 'name', type: 'String')),
        equals('this.name'),
      );
    });

    test('nullable fields keep the promoted-local IIFE (:1227)', () {
      expect(
        seam.wireExpression(const BoundaryField(name: 'note', type: 'String?')),
        equals(
          '(() { final _note = this.note; return _note == null ? null : _note; })()',
        ),
      );
    });

    test('a nullable dateTime encodes through the local', () {
      expect(
        seam.wireExpression(
          const BoundaryField(name: 'when', type: 'DateTime?'),
        ),
        equals(
          '(() { final _when = this.when; '
          "return _when == null ? null : _when.toIso8601String(); })()",
        ),
      );
    });
  });

  group('known-name walk', () {
    test('siblings resolve through the hierarchy root (:1348)', () {
      final rootStub = _node(
        className: 'Pack',
        isSealedRoot: true,
        leaf: false,
      );
      final critter = _node(
        className: 'Critter',
        superTypes: [rootStub],
        root: rootStub,
      );
      final sibling = _node(className: 'Sibling', superTypes: [rootStub]);
      final root = _node(
        className: 'Pack',
        isSealedRoot: true,
        leaf: false,
        children: [critter, sibling],
      );
      final node = _node(className: 'Critter', superTypes: [root], root: root);
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(node, const {
          'Critter': [BoundaryField(name: 'mates', type: 'List<Sibling>')],
        }),
      ]);
      expect(_compact(source), contains('Sibling.fromWire(element_mates'));
    });

    test('generic descendants NEVER join the known set (:1335)', () {
      final widget = _node(className: 'Widget', typeParameters: ['T']);
      final rack = _node(
        className: 'Rack',
        isSealedRoot: true,
        leaf: false,
        children: [widget],
      );
      final shelf = _node(className: 'Shelf', root: rack, superTypes: [rack]);
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(shelf, const {
          'Shelf': [BoundaryField(name: 'fit', type: 'Widget')],
        }),
      ]);
      final compact = _compact(source);
      expect(
        compact,
        contains(
          r"finalWidget?_fit=_boundaryAs<Widget>(raw_fit,'/fit',violations);",
        ),
      );
      expect(compact, isNot(contains('Widget.fromWire(')));
    });
  });

  group('emitted helper bodies (exact strings)', () {
    final helpers = _compact(_emit(BoundaryCodecEmitter.helperSpecs()));

    test('_boundaryDescribe null-arm and clip (:1508/:1510)', () {
      expect(helpers, contains(r"if(value==null)return'null';"));
      expect(
        helpers,
        contains(
          r"""finalclipped=text.length>60?'${text.substring(0,60)}…':text;""",
        ),
      );
    });

    test('_boundaryPrefix re-paths with + (:1524)', () {
      expect(helpers, contains('path:path+violation.path,'));
    });

    test('_boundaryAs keeps the reified is-test (:1542)', () {
      expect(helpers, contains('if(valueisT)returnvalue;'));
    });

    test('_boundaryObject accepts only Map<String, Object?> (:1565)', () {
      expect(helpers, contains('if(valueisMap<String,Object?>)returnvalue;'));
    });

    test('_boundaryList covers both list arms (:1585)', () {
      expect(helpers, contains('if(valueisList<Object?>)returnvalue;'));
      expect(
        helpers,
        contains('if(valueisList)returnList<Object?>.of(value);'),
      );
    });

    test('_boundaryDouble widens any num (:1606)', () {
      expect(helpers, contains('if(valueisdouble)returnvalue;'));
      expect(helpers, contains('if(valueisnum)returnvalue.toDouble();'));
    });

    test('_boundaryDateTime parses ISO strings (:1625/:1628/:1629/:1633)', () {
      expect(
        helpers,
        contains(
          'if(valueisDateTime)returnvalue;if(valueisString){'
          'finalparsed=DateTime.tryParse(value);if(parsed!=null)returnparsed;}',
        ),
      );
      expect(helpers, contains(r"""expected:'DateTime(ISO-8601String)',"""));
    });
  });

  group('sweep-2 survivor pins (adjacency over weak pins)', () {
    // R42B left 10/242 undetected: the `!= null` decode guards are emitted
    // verbatim in two switch arms, `_known`'s `walk(node)` is invisible for
    // non-root nodes, `_splitArguments` never saw a comma at a depth ONLY a
    // `(`/`[`/nested-`>` keeps alive, and every helper kept its `violations
    // .add(...)` deletable behind a prefix-only pin.
    test('node-element guard adjacency pins the :1057 arm (:1057)', () {
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(
          _node(className: 'Bag'),
          const {
            'Bag': [BoundaryField(name: 'kids', type: 'List<Child>')],
          },
          additionalNodes: {'Child'},
        ),
      ]);
      expect(
        _compact(source),
        contains('if(element_kids!=null){Child.fromWire(element_kids,'),
      );
    });

    test('a root node names itself only through walk(node) (:1348)', () {
      final critter = _node(className: 'Critter');
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(critter, const {
          'Critter': [BoundaryField(name: 'friends', type: 'List<Critter>')],
        }),
      ]);
      expect(
        _compact(source),
        contains('if(element_friends!=null){Critter.fromWire(element_friends,'),
      );
    });

    test('nested-angle map keys split on the TOP-LEVEL comma (:1489)', () {
      final vault = _node(className: 'Vault');
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(vault, const {
          'Vault': [
            BoundaryField(name: 'deep', type: 'Map<Map<String, int>, double>'),
          ],
        }),
      ]);
      expect(
        _compact(source),
        contains('element_deep=_boundaryDouble(map_deep[entry.key],'),
      );
    });

    test(
      'parenthesized type args keep depth alive across their comma (:1489)',
      () {
        final vault = _node(className: 'Vault');
        final source = _emit([
          const BoundaryCodecEmitter().fromWire(vault, const {
            'Vault': [
              BoundaryField(
                name: 'fns',
                type: 'Map<void Function(int, String), double>',
              ),
            ],
          }),
        ]);
        expect(
          _compact(source),
          contains('element_fns=_boundaryDouble(map_fns[entry.key],'),
        );
      },
    );

    test('bracket suffixes keep depth alive across their comma (:1489)', () {
      final vault = _node(className: 'Vault');
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(vault, const {
          'Vault': [
            BoundaryField(name: 'mats', type: 'Map<List<int>[], double>'),
          ],
        }),
      ]);
      expect(
        _compact(source),
        contains('element_mats=_boundaryDouble(map_mats[entry.key],'),
      );
    });

    test('double-closed angle runs decrement via > (:1490)', () {
      final vault = _node(className: 'Vault');
      final source = _emit([
        const BoundaryCodecEmitter().fromWire(vault, const {
          'Vault': [
            BoundaryField(name: 'tiers2', type: 'Map<List<List<int>>, double>'),
          ],
        }),
      ]);
      expect(
        _compact(source),
        contains('element_tiers2=_boundaryDouble(map_tiers2[entry.key],'),
      );
    });

    test('_boundaryAs reports the violation, not just the early return', () {
      expect(
        _compact(_emit(BoundaryCodecEmitter.helperSpecs())),
        contains(
          r"if(valueisT)returnvalue;violations.add("
          r"FieldViolation(path:path,expected:'$T',"
          r"actual:_boundaryDescribe(value),),);",
        ),
      );
    });

    test(
      '_boundaryObject reports the violation, not just the early return',
      () {
        expect(
          _compact(_emit(BoundaryCodecEmitter.helperSpecs())),
          contains(
            'if(valueisMap<String,Object?>)returnvalue;violations.add('
            "FieldViolation(path:path,expected:'Map<String,Object?>',"
            'actual:_boundaryDescribe(value),),);',
          ),
        );
      },
    );

    test('_boundaryList reports the violation, not just the fallbacks', () {
      expect(
        _compact(_emit(BoundaryCodecEmitter.helperSpecs())),
        contains(
          'if(valueisList)returnList<Object?>.of(value);violations.add('
          "FieldViolation(path:path,expected:'List<Object?>',"
          'actual:_boundaryDescribe(value),),);',
        ),
      );
    });

    test('_boundaryDouble reports the violation, not just the widening', () {
      expect(
        _compact(_emit(BoundaryCodecEmitter.helperSpecs())),
        contains(
          'if(valueisnum)returnvalue.toDouble();violations.add('
          "FieldViolation(path:path,expected:'double',"
          'actual:_boundaryDescribe(value),),);',
        ),
      );
    });
  });
}
