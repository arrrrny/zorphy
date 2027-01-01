// E2E for issue #231: the composed v3 part of the example library must carry
// the union matcher (`when` / `maybeWhen`) and sibling-morphing
// (`changeTo<Sibling>`) surfaces, including over GENERIC hierarchies — the
// shapes a clean consumer probe generated 0 outputs for before this change.
//
// Follows the issue_223 e2e pattern: the part file is produced by
// `dart run build_runner build` inside example/, provisioned on demand by
// `provisionExampleFixture` (issue #287) so a fresh clone needs no manual build
// step, and asserted here. The runtime behavior on top of this surface is
// pinned by example/test/v3_union_runtime_test.dart.

import 'package:test/test.dart';

import '../support/provision_example_fixture.dart';

void main() {
  late String v3;

  setUpAll(() {
    v3 = provisionExampleFixture();
  });

  group('#231 v3 union matchers — e2e build_runner smoke', () {
    test('AsyncStatus union: when + maybeWhen extension on the root', () {
      expect(v3, contains('extension AsyncStatusWhenE on AsyncStatus'));
      expect(v3, contains('T when<T>({'));
      expect(v3, contains('maybeWhen'));
      expect(v3, contains('Loading value => loading(value)'));
      expect(v3, contains('Ready value => ready(value)'));
    });

    test('AsyncStatus union: changeTo morphs in both directions', () {
      expect(v3, contains('extension ReadyMorphing on Ready'));
      expect(v3, contains('Loading changeToLoading()'));
      expect(v3, contains('extension LoadingMorphing on Loading'));
      expect(v3, contains('Ready changeToReady({required String value})'));
    });

    test(
      'generic union AsyncSlice<T>: classes, leaves and matcher carry T',
      () {
        expect(v3, contains('sealed class AsyncSlice<T>'));
        expect(v3, contains('final class SliceData<T> extends AsyncSlice<T>'));
        expect(
          v3,
          contains('final class SliceLoading<T> extends AsyncSlice<T>'),
        );
        expect(v3, contains('extension AsyncSliceWhenE<T> on AsyncSlice<T>'));
        expect(v3, contains('SliceData<T> value => sliceData(value)'));
        expect(v3, contains('SliceLoading<T> value => sliceLoading(value)'));
      },
    );

    test('generic union morphing extension carries T', () {
      expect(v3, contains('extension SliceDataMorphing<T> on SliceData<T>'));
      expect(v3, contains('SliceLoading<T> changeToSliceLoading()'));
      expect(
        v3,
        contains('extension SliceLoadingMorphing<T> on SliceLoading<T>'),
      );
      expect(
        v3,
        contains('SliceData<T> changeToSliceData({required T value})'),
      );
    });

    test('bounded generic union: T extends num reaches every member', () {
      expect(v3, contains('sealed class BoundedSlice<T extends num>'));
      expect(
        v3,
        contains(
          'final class BoundedData<T extends num> extends BoundedSlice<T>',
        ),
      );
      expect(
        v3,
        contains(
          'extension BoundedSliceWhenE<T extends num> on BoundedSlice<T>',
        ),
      );
      expect(
        v3,
        contains(
          'extension BoundedDataMorphing<T extends num> on BoundedData<T>',
        ),
      );
    });

    test('#1700: the AsyncStatus union root and variant carry a static value descriptor', () {
      // arrrrny/zorphy#1700: a @ZorphyUnion member is an identity-free wire
      // type, so the regenerated part emits a static ZorphyValueDescriptor with
      // a typeName on the root and every variant. example/test/
      // v3_union_runtime_test compiles this whole part, so the widened
      // ZorphyValueDescriptor bound (accepting a union root) is proven to
      // compile here. dart format wraps the implements clause, so compare on a
      // whitespace-collapsed view (the file's existing pattern).
      final flat = v3.replaceAll(RegExp(r'\s+'), ' ');
      expect(
        flat,
        contains('static const ZorphyValueDescriptor<AsyncStatus> descriptor'),
      );
      expect(
        flat,
        contains(
          '_AsyncStatusDescriptor implements ZorphyValueDescriptor<AsyncStatus>',
        ),
      );
      expect(
        flat,
        contains('static const ZorphyValueDescriptor<Ready> descriptor'),
      );
      expect(flat, contains('String get typeName'));
    });

    test('entity sibling pair: changeTo copies shared fields verbatim', () {
      expect(v3, contains('extension OpenTaskMorphing on OpenTask'));
      expect(v3, contains('DoneTask changeToDoneTask({'));
      expect(v3, contains('required String result'));
      // dart format wraps the fromTrusted(...) call across lines and keeps a
      // trailing comma, so compare with whitespace collapsed rather than
      // pinning one line layout.
      expect(
        v3.replaceAll(RegExp(r'\s+'), ' '),
        contains(
          'return DoneTask.fromTrusted( result: result, id: id, createdAt: createdAt, tags: tags, );',
        ),
      );
      expect(v3, contains('extension DoneTaskMorphing on DoneTask'));
      expect(
        v3,
        contains('OpenTask changeToOpenTask({required String assignee})'),
      );
    });
  });
}
