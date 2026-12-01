import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  const root = _State(_Draft('title', 10), 2);
  const draftLens = ZorphyLens<_State, _Draft>(
    path: '/draft',
    get: _readDraft,
    set: _writeDraft,
  );
  const valueLens = ZorphyLens<_Draft, int>(
    path: '/value',
    get: _readValue,
    set: _writeValue,
  );

  test('constructor preserves path and read/write behavior', () {
    expect(draftLens.path, '/draft');
    expect(draftLens.get(root), root.draft);
    final updated = draftLens.set(root, const _Draft('new', 3));
    expect(updated.draft, const _Draft('new', 3));
    expect(updated.selectedTab, root.selectedTab);
    expect(identical(updated, root), isFalse);
    expect(root.draft, const _Draft('title', 10));
  });

  test('then concatenates paths and reads through both lenses', () {
    final composed = draftLens.then(valueLens);
    expect(composed.path, '/draft/value');
    expect(composed.get(root), 10);
  });

  test('then writes the leaf and preserves every sibling', () {
    final composed = draftLens.then(valueLens);
    final updated = composed.set(root, 4);

    expect(updated.draft.value, 4);
    expect(updated.draft.title, 'title');
    expect(updated.selectedTab, 2);
    expect(identical(updated, root), isFalse);
    expect(identical(updated.draft, root.draft), isFalse);
    expect(root.draft.value, 10);
  });

  test('direct lens obeys put-get, get-put, and put-put', () {
    const replacement = _Draft('replacement', 7);
    expect(draftLens.get(draftLens.set(root, replacement)), replacement);
    expect(draftLens.set(root, draftLens.get(root)), root);
    expect(
      draftLens.set(draftLens.set(root, const _Draft('a', 1)), replacement),
      draftLens.set(root, replacement),
    );
  });

  test('composed lens obeys put-get, get-put, and put-put', () {
    final composed = draftLens.then(valueLens);
    expect(composed.get(composed.set(root, 8)), 8);
    expect(composed.set(root, composed.get(root)), root);
    expect(composed.set(composed.set(root, 1), 8), composed.set(root, 8));
  });
}

final class _Draft {
  final String title;
  final int value;

  const _Draft(this.title, this.value);

  _Draft copyWith({String? title, int? value}) =>
      _Draft(title ?? this.title, value ?? this.value);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _Draft && other.title == title && other.value == value;

  @override
  int get hashCode => Object.hash(title, value);
}

final class _State {
  final _Draft draft;
  final int selectedTab;

  const _State(this.draft, this.selectedTab);

  _State copyWith({_Draft? draft, int? selectedTab}) =>
      _State(draft ?? this.draft, selectedTab ?? this.selectedTab);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _State &&
          other.draft == draft &&
          other.selectedTab == selectedTab;

  @override
  int get hashCode => Object.hash(draft, selectedTab);
}

_Draft _readDraft(_State root) => root.draft;

_State _writeDraft(_State root, _Draft value) => root.copyWith(draft: value);

int _readValue(_Draft root) => root.value;

_Draft _writeValue(_Draft root, int value) => root.copyWith(value: value);
