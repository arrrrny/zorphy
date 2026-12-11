import 'package:zorphy_annotation/zorphy.dart';

const _unset = Object();

enum PatchProbeStatus {
  active('A'),
  paused('P');

  const PatchProbeStatus(this.name);

  /// Deliberately shadows the `EnumName.name` extension: an enhanced enum may
  /// declare its own `name` member, so a generated patch that writes
  /// `element.name` (static type = this enum) disagrees with the decoder's
  /// `candidate.name` (static type `E extends Enum` → the extension). The
  /// emitter must name the identifier through `EnumName` explicitly (#1003).
  final String name;
}

final class ProbeAddress {
  const ProbeAddress({required this.street, required this.city});

  final String street;
  final String city;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProbeAddress && other.street == street && other.city == city;

  @override
  int get hashCode => Object.hash(street, city);
}

final class PatchProbe {
  const PatchProbe({
    required this.id,
    required this.title,
    required this.tags,
    required this.scores,
    required this.counts,
    required this.status,
    required this.address,
    this.previousAddress,
    this.statuses = const <PatchProbeStatus>[],
    this.statusLabels = const <String, PatchProbeStatus>{},
    this.statusSet = const <PatchProbeStatus>{},
    this.optionalStatus,
    this.nestedStatuses = const <String, List<PatchProbeStatus>>{},
    this.statusKeys = const <PatchProbeStatus, String>{},
  });

  final String id;
  final String title;
  final List<String> tags;
  final Map<String, int> scores;
  final Map<int, int> counts;
  final PatchProbeStatus status;
  final ProbeAddress address;
  final ProbeAddress? previousAddress;
  final List<PatchProbeStatus> statuses;
  final Map<String, PatchProbeStatus> statusLabels;
  final Set<PatchProbeStatus> statusSet;
  final PatchProbeStatus? optionalStatus;
  final Map<String, List<PatchProbeStatus>> nestedStatuses;
  final Map<PatchProbeStatus, String> statusKeys;

  PatchProbe copyWith({
    String? id,
    String? title,
    List<String>? tags,
    Map<String, int>? scores,
    Map<int, int>? counts,
    PatchProbeStatus? status,
    ProbeAddress? address,
    Object? previousAddress = _unset,
    List<PatchProbeStatus>? statuses,
    Map<String, PatchProbeStatus>? statusLabels,
    Set<PatchProbeStatus>? statusSet,
    Object? optionalStatus = _unset,
    Map<String, List<PatchProbeStatus>>? nestedStatuses,
    Map<PatchProbeStatus, String>? statusKeys,
  }) {
    return PatchProbe(
      id: id ?? this.id,
      title: title ?? this.title,
      tags: tags ?? this.tags,
      scores: scores ?? this.scores,
      counts: counts ?? this.counts,
      status: status ?? this.status,
      address: address ?? this.address,
      previousAddress: identical(previousAddress, _unset)
          ? this.previousAddress
          : previousAddress as ProbeAddress?,
      statuses: statuses ?? this.statuses,
      statusLabels: statusLabels ?? this.statusLabels,
      statusSet: statusSet ?? this.statusSet,
      optionalStatus: identical(optionalStatus, _unset)
          ? this.optionalStatus
          : optionalStatus as PatchProbeStatus?,
      nestedStatuses: nestedStatuses ?? this.nestedStatuses,
      statusKeys: statusKeys ?? this.statusKeys,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchProbe &&
          other.id == id &&
          other.title == title &&
          zorphyCollectionEquals(other.tags, tags) &&
          zorphyCollectionEquals(other.scores, scores) &&
          zorphyCollectionEquals(other.counts, counts) &&
          other.status == status &&
          other.address == address &&
          other.previousAddress == previousAddress &&
          zorphyCollectionEquals(other.statuses, statuses) &&
          zorphyCollectionEquals(other.statusLabels, statusLabels) &&
          zorphyCollectionEquals(other.statusSet, statusSet) &&
          other.optionalStatus == optionalStatus &&
          ZorphyCollections.equals(other.nestedStatuses, nestedStatuses) &&
          zorphyCollectionEquals(other.statusKeys, statusKeys);

  @override
  int get hashCode => Object.hashAll([
    id,
    title,
    zorphyCollectionHash(tags),
    zorphyCollectionHash(scores),
    zorphyCollectionHash(counts),
    status,
    address,
    previousAddress,
    zorphyCollectionHash(statuses),
    zorphyCollectionHash(statusLabels),
    zorphyCollectionHash(statusSet),
    optionalStatus,
    ZorphyCollections.hash(nestedStatuses),
    zorphyCollectionHash(statusKeys),
  ]);
}

// GOLDEN-PATCH-CONTRACT-START
final class PatchProbePatch implements ZorphyPatch<PatchProbe> {
  PatchProbePatch({
    PatchValue<String> id = const PatchValue.unchanged(),
    PatchValue<String> title = const PatchValue.unchanged(),
    PatchValue<List<String>> tags = const PatchValue.unchanged(),
    PatchValue<Map<String, int>> scores = const PatchValue.unchanged(),
    PatchValue<Map<int, int>> counts = const PatchValue.unchanged(),
    PatchValue<PatchProbeStatus> status = const PatchValue.unchanged(),
    PatchValue<ProbeAddress> address = const PatchValue.unchanged(),
    PatchValue<ProbeAddress?> previousAddress = const PatchValue.unchanged(),
    PatchValue<List<PatchProbeStatus>> statuses = const PatchValue.unchanged(),
    PatchValue<Map<String, PatchProbeStatus>> statusLabels =
        const PatchValue.unchanged(),
    PatchValue<Set<PatchProbeStatus>> statusSet = const PatchValue.unchanged(),
    PatchValue<PatchProbeStatus?> optionalStatus = const PatchValue.unchanged(),
    PatchValue<Map<String, List<PatchProbeStatus>>> nestedStatuses =
        const PatchValue.unchanged(),
    PatchValue<Map<PatchProbeStatus, String>> statusKeys =
        const PatchValue.unchanged(),
  }) : id = id,
       title = title,
       tags = tags,
       scores = scores,
       counts = counts,
       status = status,
       address = address,
       previousAddress = previousAddress,
       statuses = statuses,
       statusLabels = statusLabels,
       statusSet = statusSet,
       optionalStatus = optionalStatus,
       nestedStatuses = nestedStatuses,
       statusKeys = statusKeys;

  final PatchValue<String> id;

  final PatchValue<String> title;

  final PatchValue<List<String>> tags;

  final PatchValue<Map<String, int>> scores;

  final PatchValue<Map<int, int>> counts;

  final PatchValue<PatchProbeStatus> status;

  final PatchValue<ProbeAddress> address;

  final PatchValue<ProbeAddress?> previousAddress;

  final PatchValue<List<PatchProbeStatus>> statuses;

  final PatchValue<Map<String, PatchProbeStatus>> statusLabels;

  final PatchValue<Set<PatchProbeStatus>> statusSet;

  final PatchValue<PatchProbeStatus?> optionalStatus;

  final PatchValue<Map<String, List<PatchProbeStatus>>> nestedStatuses;

  final PatchValue<Map<PatchProbeStatus, String>> statusKeys;

  PatchProbePatch withId(String value) {
    return PatchProbePatch(
      id: PatchValue.set(value),
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withTitle(String value) {
    return PatchProbePatch(
      id: this.id,
      title: PatchValue.set(value),
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withTags(List<String> value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: PatchValue.set(value),
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withScores(Map<String, int> value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: PatchValue.set(value),
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withCounts(Map<int, int> value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: PatchValue.set(value),
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withStatus(PatchProbeStatus value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: PatchValue.set(value),
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withAddress(ProbeAddress value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: PatchValue.set(value),
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withPreviousAddress(ProbeAddress? value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: PatchValue.set(value),
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withStatuses(List<PatchProbeStatus> value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: PatchValue.set(value),
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withStatusLabels(Map<String, PatchProbeStatus> value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: PatchValue.set(value),
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withStatusSet(Set<PatchProbeStatus> value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: PatchValue.set(value),
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withOptionalStatus(PatchProbeStatus? value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: PatchValue.set(value),
      nestedStatuses: this.nestedStatuses,
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withNestedStatuses(
    Map<String, List<PatchProbeStatus>> value,
  ) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: PatchValue.set(value),
      statusKeys: this.statusKeys,
    );
  }

  PatchProbePatch withStatusKeys(Map<PatchProbeStatus, String> value) {
    return PatchProbePatch(
      id: this.id,
      title: this.title,
      tags: this.tags,
      scores: this.scores,
      counts: this.counts,
      status: this.status,
      address: this.address,
      previousAddress: this.previousAddress,
      statuses: this.statuses,
      statusLabels: this.statusLabels,
      statusSet: this.statusSet,
      optionalStatus: this.optionalStatus,
      nestedStatuses: this.nestedStatuses,
      statusKeys: PatchValue.set(value),
    );
  }

  @override
  bool get isEmpty {
    return id.isUnchanged &&
        title.isUnchanged &&
        tags.isUnchanged &&
        scores.isUnchanged &&
        counts.isUnchanged &&
        status.isUnchanged &&
        address.isUnchanged &&
        previousAddress.isUnchanged &&
        statuses.isUnchanged &&
        statusLabels.isUnchanged &&
        statusSet.isUnchanged &&
        optionalStatus.isUnchanged &&
        nestedStatuses.isUnchanged &&
        statusKeys.isUnchanged;
  }

  @override
  bool get isNotEmpty {
    return !isEmpty;
  }

  @override
  PatchProbe apply(covariant PatchProbe target) {
    if (isEmpty) return target;
    return target.copyWith(
      id: this.id.isUnchanged ? target.id : this.id.valueOrNull,
      title: this.title.isUnchanged ? target.title : this.title.valueOrNull,
      tags: this.tags.isUnchanged ? target.tags : this.tags.valueOrNull,
      scores: this.scores.isUnchanged ? target.scores : this.scores.valueOrNull,
      counts: this.counts.isUnchanged ? target.counts : this.counts.valueOrNull,
      status: this.status.isUnchanged ? target.status : this.status.valueOrNull,
      address: this.address.isUnchanged
          ? target.address
          : this.address.valueOrNull,
      previousAddress: this.previousAddress.isUnchanged
          ? target.previousAddress
          : this.previousAddress.valueOrNull,
      statuses: this.statuses.isUnchanged
          ? target.statuses
          : this.statuses.valueOrNull,
      statusLabels: this.statusLabels.isUnchanged
          ? target.statusLabels
          : this.statusLabels.valueOrNull,
      statusSet: this.statusSet.isUnchanged
          ? target.statusSet
          : this.statusSet.valueOrNull,
      optionalStatus: this.optionalStatus.isUnchanged
          ? target.optionalStatus
          : this.optionalStatus.valueOrNull,
      nestedStatuses: this.nestedStatuses.isUnchanged
          ? target.nestedStatuses
          : this.nestedStatuses.valueOrNull,
      statusKeys: this.statusKeys.isUnchanged
          ? target.statusKeys
          : this.statusKeys.valueOrNull,
    );
  }

  @override
  PatchProbePatch compose(ZorphyPatch<PatchProbe> next) {
    if (next.isEmpty) return this;
    if (next is! PatchProbePatch) {
      throw ArgumentError.value(
        next,
        'next',
        'PatchProbePatch cannot compose ${next.runtimeType}',
      );
    }
    if (isEmpty) return next;
    return PatchProbePatch(
      id: next.id.isUnchanged ? this.id : next.id,
      title: next.title.isUnchanged ? this.title : next.title,
      tags: next.tags.isUnchanged ? this.tags : next.tags,
      scores: next.scores.isUnchanged ? this.scores : next.scores,
      counts: next.counts.isUnchanged ? this.counts : next.counts,
      status: next.status.isUnchanged ? this.status : next.status,
      address: next.address.isUnchanged ? this.address : next.address,
      previousAddress: next.previousAddress.isUnchanged
          ? this.previousAddress
          : next.previousAddress,
      statuses: next.statuses.isUnchanged ? this.statuses : next.statuses,
      statusLabels: next.statusLabels.isUnchanged
          ? this.statusLabels
          : next.statusLabels,
      statusSet: next.statusSet.isUnchanged ? this.statusSet : next.statusSet,
      optionalStatus: next.optionalStatus.isUnchanged
          ? this.optionalStatus
          : next.optionalStatus,
      nestedStatuses: next.nestedStatuses.isUnchanged
          ? this.nestedStatuses
          : next.nestedStatuses,
      statusKeys: next.statusKeys.isUnchanged
          ? this.statusKeys
          : next.statusKeys,
    );
  }

  @override
  PatchProbePatch invert(PatchProbe before) {
    return PatchProbePatch(
      id: this.id.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.id),
      title: this.title.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.title),
      tags: this.tags.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.tags),
      scores: this.scores.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.scores),
      counts: this.counts.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.counts),
      status: this.status.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.status),
      address: this.address.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.address),
      previousAddress: this.previousAddress.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.previousAddress),
      statuses: this.statuses.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.statuses),
      statusLabels: this.statusLabels.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.statusLabels),
      statusSet: this.statusSet.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.statusSet),
      optionalStatus: this.optionalStatus.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.optionalStatus),
      nestedStatuses: this.nestedStatuses.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.nestedStatuses),
      statusKeys: this.statusKeys.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.statusKeys),
    );
  }

  @override
  Map<String, Object?> toWire() {
    final wire = <String, Object?>{};
    if (this.id.isSet) wire['id'] = this.id.valueOrNull;
    if (this.title.isSet) wire['title'] = this.title.valueOrNull;
    if (this.tags.isSet)
      wire['tags'] = this.tags.valueOrNull?.map((element) => element).toList();
    if (this.scores.isSet)
      wire['scores'] = this.scores.valueOrNull?.map(
        (key, value) => MapEntry(key, value),
      );
    if (this.counts.isSet)
      wire['counts'] = this.counts.valueOrNull?.map(
        (key, value) => MapEntry(key, value),
      );
    if (this.status.isSet)
      wire['status'] = this.status.valueOrNull == null
          ? null
          : EnumName(this.status.valueOrNull!).name;
    if (this.address.isSet) wire['address'] = this.address.valueOrNull;
    if (this.previousAddress.isSet)
      wire['previousAddress'] = this.previousAddress.valueOrNull;
    if (this.statuses.isSet)
      wire['statuses'] = this.statuses.valueOrNull
          ?.map((element) => EnumName(element).name)
          .toList();
    if (this.statusLabels.isSet)
      wire['statusLabels'] = this.statusLabels.valueOrNull?.map(
        (key, value) => MapEntry(key, EnumName(value).name),
      );
    if (this.statusSet.isSet)
      wire['statusSet'] = this.statusSet.valueOrNull
          ?.map((element) => EnumName(element).name)
          .toList();
    if (this.optionalStatus.isSet)
      wire['optionalStatus'] = this.optionalStatus.valueOrNull == null
          ? null
          : EnumName(this.optionalStatus.valueOrNull!).name;
    if (this.nestedStatuses.isSet)
      wire['nestedStatuses'] = this.nestedStatuses.valueOrNull?.map(
        (key, value) => MapEntry(
          key,
          value.map((element) => EnumName(element).name).toList(),
        ),
      );
    if (this.statusKeys.isSet)
      wire['statusKeys'] = this.statusKeys.valueOrNull?.map(
        (key, value) => MapEntry(EnumName(key).name, value),
      );
    return wire;
  }

  Map<String, Object?> toEnvelope({Object? principalKey}) {
    return <String, Object?>{
      'entityType': 'PatchProbe',
      'patchKind': 'PatchProbe',
      'principalKey': principalKey,
      'ops': toWire(),
    };
  }

  static PatchProbePatch diff(PatchProbe previous, PatchProbe next) {
    if (identical(previous, next)) return PatchProbePatch();
    var changes = PatchProbePatch();
    if (previous.id != next.id) changes = changes.withId(next.id);
    if (previous.title != next.title) changes = changes.withTitle(next.title);
    if (!zorphyCollectionEquals(previous.tags, next.tags))
      changes = changes.withTags(next.tags);
    if (!zorphyCollectionEquals(previous.scores, next.scores))
      changes = changes.withScores(next.scores);
    if (!zorphyCollectionEquals(previous.counts, next.counts))
      changes = changes.withCounts(next.counts);
    if (previous.status != next.status)
      changes = changes.withStatus(next.status);
    if (previous.address != next.address)
      changes = changes.withAddress(next.address);
    if (previous.previousAddress != next.previousAddress)
      changes = changes.withPreviousAddress(next.previousAddress);
    if (!zorphyCollectionEquals(previous.statuses, next.statuses))
      changes = changes.withStatuses(next.statuses);
    if (!zorphyCollectionEquals(previous.statusLabels, next.statusLabels))
      changes = changes.withStatusLabels(next.statusLabels);
    if (!zorphyCollectionEquals(previous.statusSet, next.statusSet))
      changes = changes.withStatusSet(next.statusSet);
    if (previous.optionalStatus != next.optionalStatus)
      changes = changes.withOptionalStatus(next.optionalStatus);
    if (!zorphyCollectionEquals(previous.nestedStatuses, next.nestedStatuses))
      changes = changes.withNestedStatuses(next.nestedStatuses);
    if (!zorphyCollectionEquals(previous.statusKeys, next.statusKeys))
      changes = changes.withStatusKeys(next.statusKeys);
    return changes;
  }

  static ZorphyBoundaryResult<PatchProbePatch> fromWire(
    Map<String, Object?> raw,
  ) {
    final violations = <FieldViolation>[];
    final ops = ZorphyPatchWire.opsOf(raw, '', violations);
    final prefix = ZorphyPatchWire.opsPathOf(raw);
    PatchValue<String>? idValue;
    if (ops != null && ops.containsKey('id')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['id'],
        '$prefix/id',
        violations,
      );
      idValue = (() {
        final idDecoded = ZorphyPatchWire.as<String>(
          rawValue,
          '$prefix/id',
          violations,
        );
        return idDecoded == null ? null : PatchValue<String>.set(idDecoded);
      })();
    }
    PatchValue<String>? titleValue;
    if (ops != null && ops.containsKey('title')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['title'],
        '$prefix/title',
        violations,
      );
      titleValue = (() {
        final titleDecoded = ZorphyPatchWire.as<String>(
          rawValue,
          '$prefix/title',
          violations,
        );
        return titleDecoded == null
            ? null
            : PatchValue<String>.set(titleDecoded);
      })();
    }
    PatchValue<List<String>>? tagsValue;
    if (ops != null && ops.containsKey('tags')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['tags'],
        '$prefix/tags',
        violations,
      );
      tagsValue = (() {
        final tagsDecoded = ZorphyPatchWire.listValue<String>(
          rawValue,
          '$prefix/tags',
          violations,
          (element, elementPath, violations) =>
              ZorphyPatchWire.as<String>(element, elementPath, violations),
        );
        return tagsDecoded == null
            ? null
            : PatchValue<List<String>>.set(tagsDecoded);
      })();
    }
    PatchValue<Map<String, int>>? scoresValue;
    if (ops != null && ops.containsKey('scores')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['scores'],
        '$prefix/scores',
        violations,
      );
      scoresValue = (() {
        final scoresDecoded = ZorphyPatchWire.mapValue<String, int>(
          rawValue,
          '$prefix/scores',
          violations,
          decodeKey: (key, keyPath, violations) =>
              ZorphyPatchWire.as<String>(key, keyPath, violations),
          decodeValue: (entry, entryPath, violations) =>
              ZorphyPatchWire.as<int>(entry, entryPath, violations),
        );
        return scoresDecoded == null
            ? null
            : PatchValue<Map<String, int>>.set(scoresDecoded);
      })();
    }
    PatchValue<Map<int, int>>? countsValue;
    if (ops != null && ops.containsKey('counts')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['counts'],
        '$prefix/counts',
        violations,
      );
      countsValue = (() {
        final countsDecoded = ZorphyPatchWire.mapValue<int, int>(
          rawValue,
          '$prefix/counts',
          violations,
          decodeKey: (key, keyPath, violations) =>
              ZorphyPatchWire.as<int>(key, keyPath, violations),
          decodeValue: (entry, entryPath, violations) =>
              ZorphyPatchWire.as<int>(entry, entryPath, violations),
        );
        return countsDecoded == null
            ? null
            : PatchValue<Map<int, int>>.set(countsDecoded);
      })();
    }
    PatchValue<PatchProbeStatus>? statusValue;
    if (ops != null && ops.containsKey('status')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['status'],
        '$prefix/status',
        violations,
      );
      statusValue = (() {
        final statusDecoded = ZorphyPatchWire.enumByName<PatchProbeStatus>(
          PatchProbeStatus.values,
          rawValue,
          '$prefix/status',
          violations,
        );
        return statusDecoded == null
            ? null
            : PatchValue<PatchProbeStatus>.set(statusDecoded);
      })();
    }
    PatchValue<ProbeAddress>? addressValue;
    if (ops != null && ops.containsKey('address')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['address'],
        '$prefix/address',
        violations,
      );
      addressValue = (() {
        final addressDecoded = ZorphyPatchWire.as<ProbeAddress>(
          rawValue,
          '$prefix/address',
          violations,
        );
        return addressDecoded == null
            ? null
            : PatchValue<ProbeAddress>.set(addressDecoded);
      })();
    }
    PatchValue<ProbeAddress?>? previousAddressValue;
    if (ops != null && ops.containsKey('previousAddress')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['previousAddress'],
        '$prefix/previousAddress',
        violations,
      );
      previousAddressValue = (() {
        if (rawValue == null) return PatchValue<ProbeAddress?>.set(null);
        final previousAddressDecoded = ZorphyPatchWire.as<ProbeAddress>(
          rawValue,
          '$prefix/previousAddress',
          violations,
        );
        return previousAddressDecoded == null
            ? null
            : PatchValue<ProbeAddress?>.set(previousAddressDecoded);
      })();
    }
    PatchValue<List<PatchProbeStatus>>? statusesValue;
    if (ops != null && ops.containsKey('statuses')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['statuses'],
        '$prefix/statuses',
        violations,
      );
      statusesValue = (() {
        final statusesDecoded = ZorphyPatchWire.listValue<PatchProbeStatus>(
          rawValue,
          '$prefix/statuses',
          violations,
          (element, elementPath, violations) =>
              ZorphyPatchWire.enumByName<PatchProbeStatus>(
                PatchProbeStatus.values,
                element,
                elementPath,
                violations,
              ),
        );
        return statusesDecoded == null
            ? null
            : PatchValue<List<PatchProbeStatus>>.set(statusesDecoded);
      })();
    }
    PatchValue<Map<String, PatchProbeStatus>>? statusLabelsValue;
    if (ops != null && ops.containsKey('statusLabels')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['statusLabels'],
        '$prefix/statusLabels',
        violations,
      );
      statusLabelsValue = (() {
        final statusLabelsDecoded =
            ZorphyPatchWire.mapValue<String, PatchProbeStatus>(
              rawValue,
              '$prefix/statusLabels',
              violations,
              decodeKey: (key, keyPath, violations) =>
                  ZorphyPatchWire.as<String>(key, keyPath, violations),
              decodeValue: (entry, entryPath, violations) =>
                  ZorphyPatchWire.enumByName<PatchProbeStatus>(
                    PatchProbeStatus.values,
                    entry,
                    entryPath,
                    violations,
                  ),
            );
        return statusLabelsDecoded == null
            ? null
            : PatchValue<Map<String, PatchProbeStatus>>.set(
                statusLabelsDecoded,
              );
      })();
    }
    PatchValue<Set<PatchProbeStatus>>? statusSetValue;
    if (ops != null && ops.containsKey('statusSet')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['statusSet'],
        '$prefix/statusSet',
        violations,
      );
      statusSetValue = (() {
        final statusSetDecoded = ZorphyPatchWire.listValue<PatchProbeStatus>(
          rawValue,
          '$prefix/statusSet',
          violations,
          (element, elementPath, violations) =>
              ZorphyPatchWire.enumByName<PatchProbeStatus>(
                PatchProbeStatus.values,
                element,
                elementPath,
                violations,
              ),
        )?.toSet();
        return statusSetDecoded == null
            ? null
            : PatchValue<Set<PatchProbeStatus>>.set(statusSetDecoded);
      })();
    }
    PatchValue<PatchProbeStatus?>? optionalStatusValue;
    if (ops != null && ops.containsKey('optionalStatus')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['optionalStatus'],
        '$prefix/optionalStatus',
        violations,
      );
      optionalStatusValue = (() {
        if (rawValue == null) return PatchValue<PatchProbeStatus?>.set(null);
        final optionalStatusDecoded =
            ZorphyPatchWire.enumByName<PatchProbeStatus>(
              PatchProbeStatus.values,
              rawValue,
              '$prefix/optionalStatus',
              violations,
            );
        return optionalStatusDecoded == null
            ? null
            : PatchValue<PatchProbeStatus?>.set(optionalStatusDecoded);
      })();
    }
    PatchValue<Map<String, List<PatchProbeStatus>>>? nestedStatusesValue;
    if (ops != null && ops.containsKey('nestedStatuses')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['nestedStatuses'],
        '$prefix/nestedStatuses',
        violations,
      );
      nestedStatusesValue = (() {
        final nestedStatusesDecoded =
            ZorphyPatchWire.mapValue<String, List<PatchProbeStatus>>(
              rawValue,
              '$prefix/nestedStatuses',
              violations,
              decodeKey: (key, keyPath, violations) =>
                  ZorphyPatchWire.as<String>(key, keyPath, violations),
              decodeValue: (entry, entryPath, violations) =>
                  ZorphyPatchWire.listValue<PatchProbeStatus>(
                    entry,
                    entryPath,
                    violations,
                    (element, elementPath, violations) =>
                        ZorphyPatchWire.enumByName<PatchProbeStatus>(
                          PatchProbeStatus.values,
                          element,
                          elementPath,
                          violations,
                        ),
                  ),
            );
        return nestedStatusesDecoded == null
            ? null
            : PatchValue<Map<String, List<PatchProbeStatus>>>.set(
                nestedStatusesDecoded,
              );
      })();
    }
    PatchValue<Map<PatchProbeStatus, String>>? statusKeysValue;
    if (ops != null && ops.containsKey('statusKeys')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['statusKeys'],
        '$prefix/statusKeys',
        violations,
      );
      statusKeysValue = (() {
        final statusKeysDecoded =
            ZorphyPatchWire.mapValue<PatchProbeStatus, String>(
              rawValue,
              '$prefix/statusKeys',
              violations,
              decodeKey: (key, keyPath, violations) =>
                  ZorphyPatchWire.enumByName<PatchProbeStatus>(
                    PatchProbeStatus.values,
                    key,
                    keyPath,
                    violations,
                  ),
              decodeValue: (entry, entryPath, violations) =>
                  ZorphyPatchWire.as<String>(entry, entryPath, violations),
            );
        return statusKeysDecoded == null
            ? null
            : PatchValue<Map<PatchProbeStatus, String>>.set(statusKeysDecoded);
      })();
    }
    if (violations.isNotEmpty) {
      return BoundaryErr<PatchProbePatch>(
        targetType: 'PatchProbePatch',
        violations: violations,
      );
    }
    return BoundaryOk<PatchProbePatch>(
      PatchProbePatch(
        id: idValue ?? const PatchValue<String>.unchanged(),
        title: titleValue ?? const PatchValue<String>.unchanged(),
        tags: tagsValue ?? const PatchValue<List<String>>.unchanged(),
        scores: scoresValue ?? const PatchValue<Map<String, int>>.unchanged(),
        counts: countsValue ?? const PatchValue<Map<int, int>>.unchanged(),
        status: statusValue ?? const PatchValue<PatchProbeStatus>.unchanged(),
        address: addressValue ?? const PatchValue<ProbeAddress>.unchanged(),
        previousAddress:
            previousAddressValue ?? const PatchValue<ProbeAddress?>.unchanged(),
        statuses:
            statusesValue ??
            const PatchValue<List<PatchProbeStatus>>.unchanged(),
        statusLabels:
            statusLabelsValue ??
            const PatchValue<Map<String, PatchProbeStatus>>.unchanged(),
        statusSet:
            statusSetValue ??
            const PatchValue<Set<PatchProbeStatus>>.unchanged(),
        optionalStatus:
            optionalStatusValue ??
            const PatchValue<PatchProbeStatus?>.unchanged(),
        nestedStatuses:
            nestedStatusesValue ??
            const PatchValue<Map<String, List<PatchProbeStatus>>>.unchanged(),
        statusKeys:
            statusKeysValue ??
            const PatchValue<Map<PatchProbeStatus, String>>.unchanged(),
      ),
    );
  }
}
// GOLDEN-PATCH-CONTRACT-END
