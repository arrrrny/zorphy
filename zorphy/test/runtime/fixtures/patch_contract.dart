import 'dart:typed_data';

import 'package:zorphy_annotation/zorphy_annotation.dart';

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

/// A keyed element: [principalKey] is the identity a keyed list delta uses, so
/// a one-price change is one element operation instead of a whole-list
/// replacement (#1001).
final class ProbeOffer {
  const ProbeOffer({required this.id, required this.price});

  final String id;
  final int price;

  String get principalKey => id;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProbeOffer && other.id == id && other.price == price;

  @override
  int get hashCode => Object.hash(id, price);

  @override
  String toString() => 'ProbeOffer($id, $price)';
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
    this.offers = const <ProbeOffer>[],
    this.duration,
    this.bytes,
    this.link,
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
  final List<ProbeOffer> offers;
  final Duration? duration;
  final Uint8List? bytes;
  final Uri? link;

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
    List<ProbeOffer>? offers,
    Object? duration = _unset,
    Object? bytes = _unset,
    Object? link = _unset,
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
      offers: offers ?? this.offers,
      duration: identical(duration, _unset)
          ? this.duration
          : duration as Duration?,
      bytes: identical(bytes, _unset) ? this.bytes : bytes as Uint8List?,
      link: identical(link, _unset) ? this.link : link as Uri?,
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
          zorphyCollectionEquals(other.statusKeys, statusKeys) &&
          zorphyCollectionEquals(other.offers, offers) &&
          other.duration == duration &&
          other.bytes == bytes &&
          other.link == link;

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
    zorphyCollectionHash(offers),
    duration,
    bytes,
    link,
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
    PatchValue<List<ProbeOffer>> offers = const PatchValue.unchanged(),
    PatchValue<Duration?> duration = const PatchValue.unchanged(),
    PatchValue<Uint8List?> bytes = const PatchValue.unchanged(),
    PatchValue<Uri?> link = const PatchValue.unchanged(),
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
       statusKeys = statusKeys,
       offers = offers,
       duration = duration,
       bytes = bytes,
       link = link;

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

  final PatchValue<List<ProbeOffer>> offers;

  final PatchValue<Duration?> duration;

  final PatchValue<Uint8List?> bytes;

  final PatchValue<Uri?> link;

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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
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
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
    );
  }

  PatchProbePatch withOffers(List<ProbeOffer> value) {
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
      statusKeys: this.statusKeys,
      offers: PatchValue.set(value),
      duration: this.duration,
      bytes: this.bytes,
      link: this.link,
    );
  }

  PatchProbePatch withDuration(Duration? value) {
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
      statusKeys: this.statusKeys,
      offers: this.offers,
      duration: PatchValue.set(value),
      bytes: this.bytes,
      link: this.link,
    );
  }

  PatchProbePatch withBytes(Uint8List? value) {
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
      statusKeys: this.statusKeys,
      offers: this.offers,
      duration: this.duration,
      bytes: PatchValue.set(value),
      link: this.link,
    );
  }

  PatchProbePatch withLink(Uri? value) {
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
      statusKeys: this.statusKeys,
      offers: this.offers,
      duration: this.duration,
      bytes: this.bytes,
      link: PatchValue.set(value),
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
        statusKeys.isUnchanged &&
        offers.isUnchanged &&
        duration.isUnchanged &&
        bytes.isUnchanged &&
        link.isUnchanged;
  }

  @override
  bool get isNotEmpty {
    return !isEmpty;
  }

  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    for (final pointer in this.id.changedPaths) {
      paths.add(pointer.isEmpty ? '/id' : '/id$pointer');
    }
    for (final pointer in this.title.changedPaths) {
      paths.add(pointer.isEmpty ? '/title' : '/title$pointer');
    }
    for (final pointer in this.tags.changedPaths) {
      paths.add(pointer.isEmpty ? '/tags' : '/tags$pointer');
    }
    for (final pointer in this.scores.changedPaths) {
      paths.add(pointer.isEmpty ? '/scores' : '/scores$pointer');
    }
    for (final pointer in this.counts.changedPaths) {
      paths.add(pointer.isEmpty ? '/counts' : '/counts$pointer');
    }
    for (final pointer in this.status.changedPaths) {
      paths.add(pointer.isEmpty ? '/status' : '/status$pointer');
    }
    for (final pointer in this.address.changedPaths) {
      paths.add(pointer.isEmpty ? '/address' : '/address$pointer');
    }
    for (final pointer in this.previousAddress.changedPaths) {
      paths.add(
        pointer.isEmpty ? '/previousAddress' : '/previousAddress$pointer',
      );
    }
    for (final pointer in this.statuses.changedPaths) {
      paths.add(pointer.isEmpty ? '/statuses' : '/statuses$pointer');
    }
    for (final pointer in this.statusLabels.changedPaths) {
      paths.add(pointer.isEmpty ? '/statusLabels' : '/statusLabels$pointer');
    }
    for (final pointer in this.statusSet.changedPaths) {
      paths.add(pointer.isEmpty ? '/statusSet' : '/statusSet$pointer');
    }
    for (final pointer in this.optionalStatus.changedPaths) {
      paths.add(
        pointer.isEmpty ? '/optionalStatus' : '/optionalStatus$pointer',
      );
    }
    for (final pointer in this.nestedStatuses.changedPaths) {
      paths.add(
        pointer.isEmpty ? '/nestedStatuses' : '/nestedStatuses$pointer',
      );
    }
    for (final pointer in this.statusKeys.changedPaths) {
      paths.add(pointer.isEmpty ? '/statusKeys' : '/statusKeys$pointer');
    }
    for (final pointer in this.offers.changedPaths) {
      paths.add(pointer.isEmpty ? '/offers' : '/offers$pointer');
    }
    for (final pointer in this.duration.changedPaths) {
      paths.add(pointer.isEmpty ? '/duration' : '/duration$pointer');
    }
    for (final pointer in this.bytes.changedPaths) {
      paths.add(pointer.isEmpty ? '/bytes' : '/bytes$pointer');
    }
    for (final pointer in this.link.changedPaths) {
      paths.add(pointer.isEmpty ? '/link' : '/link$pointer');
    }
    return paths;
  }

  @override
  PatchProbe apply(covariant PatchProbe target) {
    if (isEmpty) return target;
    return target.copyWith(
      id: this.id.isUnchanged ? target.id : this.id.valueOrNull,
      title: this.title.isUnchanged ? target.title : this.title.valueOrNull,
      tags: this.tags.isUnchanged ? target.tags : this.tags.valueOrNull,
      scores: this.scores.isUnchanged
          ? target.scores
          : this.scores.isDelta
          ? this.scores.deltaOrNull!.apply(target.scores)
          : this.scores.valueOrNull,
      counts: this.counts.isUnchanged
          ? target.counts
          : this.counts.isDelta
          ? this.counts.deltaOrNull!.apply(target.counts)
          : this.counts.valueOrNull,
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
          : this.statusLabels.isDelta
          ? this.statusLabels.deltaOrNull!.apply(target.statusLabels)
          : this.statusLabels.valueOrNull,
      statusSet: this.statusSet.isUnchanged
          ? target.statusSet
          : this.statusSet.isDelta
          ? this.statusSet.deltaOrNull!.apply(target.statusSet)
          : this.statusSet.valueOrNull,
      optionalStatus: this.optionalStatus.isUnchanged
          ? target.optionalStatus
          : this.optionalStatus.valueOrNull,
      nestedStatuses: this.nestedStatuses.isUnchanged
          ? target.nestedStatuses
          : this.nestedStatuses.isDelta
          ? this.nestedStatuses.deltaOrNull!.apply(target.nestedStatuses)
          : this.nestedStatuses.valueOrNull,
      statusKeys: this.statusKeys.isUnchanged
          ? target.statusKeys
          : this.statusKeys.isDelta
          ? this.statusKeys.deltaOrNull!.apply(target.statusKeys)
          : this.statusKeys.valueOrNull,
      offers: this.offers.isUnchanged
          ? target.offers
          : this.offers.isDelta
          ? this.offers.deltaOrNull!.apply(target.offers)
          : this.offers.valueOrNull,
      duration: this.duration.isUnchanged
          ? target.duration
          : this.duration.valueOrNull,
      bytes: this.bytes.isUnchanged ? target.bytes : this.bytes.valueOrNull,
      link: this.link.isUnchanged ? target.link : this.link.valueOrNull,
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
      scores: next.scores.isUnchanged
          ? this.scores
          : next.scores.isSet
          ? next.scores
          : this.scores.isUnchanged
          ? next.scores
          : this.scores.isDelta
          ? PatchValue.delta(
              this.scores.deltaOrNull!.compose(next.scores.deltaOrNull!),
            )
          : PatchValue.set(
              next.scores.deltaOrNull!.apply(this.scores.valueOrNull!),
            ),
      counts: next.counts.isUnchanged
          ? this.counts
          : next.counts.isSet
          ? next.counts
          : this.counts.isUnchanged
          ? next.counts
          : this.counts.isDelta
          ? PatchValue.delta(
              this.counts.deltaOrNull!.compose(next.counts.deltaOrNull!),
            )
          : PatchValue.set(
              next.counts.deltaOrNull!.apply(this.counts.valueOrNull!),
            ),
      status: next.status.isUnchanged ? this.status : next.status,
      address: next.address.isUnchanged ? this.address : next.address,
      previousAddress: next.previousAddress.isUnchanged
          ? this.previousAddress
          : next.previousAddress,
      statuses: next.statuses.isUnchanged ? this.statuses : next.statuses,
      statusLabels: next.statusLabels.isUnchanged
          ? this.statusLabels
          : next.statusLabels.isSet
          ? next.statusLabels
          : this.statusLabels.isUnchanged
          ? next.statusLabels
          : this.statusLabels.isDelta
          ? PatchValue.delta(
              this.statusLabels.deltaOrNull!.compose(
                next.statusLabels.deltaOrNull!,
              ),
            )
          : PatchValue.set(
              next.statusLabels.deltaOrNull!.apply(
                this.statusLabels.valueOrNull!,
              ),
            ),
      statusSet: next.statusSet.isUnchanged
          ? this.statusSet
          : next.statusSet.isSet
          ? next.statusSet
          : this.statusSet.isUnchanged
          ? next.statusSet
          : this.statusSet.isDelta
          ? PatchValue.delta(
              this.statusSet.deltaOrNull!.compose(next.statusSet.deltaOrNull!),
            )
          : PatchValue.set(
              next.statusSet.deltaOrNull!.apply(this.statusSet.valueOrNull!),
            ),
      optionalStatus: next.optionalStatus.isUnchanged
          ? this.optionalStatus
          : next.optionalStatus,
      nestedStatuses: next.nestedStatuses.isUnchanged
          ? this.nestedStatuses
          : next.nestedStatuses.isSet
          ? next.nestedStatuses
          : this.nestedStatuses.isUnchanged
          ? next.nestedStatuses
          : this.nestedStatuses.isDelta
          ? PatchValue.delta(
              this.nestedStatuses.deltaOrNull!.compose(
                next.nestedStatuses.deltaOrNull!,
              ),
            )
          : PatchValue.set(
              next.nestedStatuses.deltaOrNull!.apply(
                this.nestedStatuses.valueOrNull!,
              ),
            ),
      statusKeys: next.statusKeys.isUnchanged
          ? this.statusKeys
          : next.statusKeys.isSet
          ? next.statusKeys
          : this.statusKeys.isUnchanged
          ? next.statusKeys
          : this.statusKeys.isDelta
          ? PatchValue.delta(
              this.statusKeys.deltaOrNull!.compose(
                next.statusKeys.deltaOrNull!,
              ),
            )
          : PatchValue.set(
              next.statusKeys.deltaOrNull!.apply(this.statusKeys.valueOrNull!),
            ),
      offers: next.offers.isUnchanged
          ? this.offers
          : next.offers.isSet
          ? next.offers
          : this.offers.isUnchanged
          ? next.offers
          : this.offers.isDelta
          ? PatchValue.delta(
              this.offers.deltaOrNull!.compose(next.offers.deltaOrNull!),
            )
          : PatchValue.set(
              next.offers.deltaOrNull!.apply(this.offers.valueOrNull!),
            ),
      duration: next.duration.isUnchanged ? this.duration : next.duration,
      bytes: next.bytes.isUnchanged ? this.bytes : next.bytes,
      link: next.link.isUnchanged ? this.link : next.link,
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
          : this.scores.isDelta
          ? PatchValue.delta(this.scores.deltaOrNull!.invert(before.scores))
          : PatchValue.set(before.scores),
      counts: this.counts.isUnchanged
          ? const PatchValue.unchanged()
          : this.counts.isDelta
          ? PatchValue.delta(this.counts.deltaOrNull!.invert(before.counts))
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
          : this.statusLabels.isDelta
          ? PatchValue.delta(
              this.statusLabels.deltaOrNull!.invert(before.statusLabels),
            )
          : PatchValue.set(before.statusLabels),
      statusSet: this.statusSet.isUnchanged
          ? const PatchValue.unchanged()
          : this.statusSet.isDelta
          ? PatchValue.delta(
              this.statusSet.deltaOrNull!.invert(before.statusSet),
            )
          : PatchValue.set(before.statusSet),
      optionalStatus: this.optionalStatus.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.optionalStatus),
      nestedStatuses: this.nestedStatuses.isUnchanged
          ? const PatchValue.unchanged()
          : this.nestedStatuses.isDelta
          ? PatchValue.delta(
              this.nestedStatuses.deltaOrNull!.invert(before.nestedStatuses),
            )
          : PatchValue.set(before.nestedStatuses),
      statusKeys: this.statusKeys.isUnchanged
          ? const PatchValue.unchanged()
          : this.statusKeys.isDelta
          ? PatchValue.delta(
              this.statusKeys.deltaOrNull!.invert(before.statusKeys),
            )
          : PatchValue.set(before.statusKeys),
      offers: this.offers.isUnchanged
          ? const PatchValue.unchanged()
          : this.offers.isDelta
          ? PatchValue.delta(this.offers.deltaOrNull!.invert(before.offers))
          : PatchValue.set(before.offers),
      duration: this.duration.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.duration),
      bytes: this.bytes.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.bytes),
      link: this.link.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.link),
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
    if (this.scores.isDelta)
      wire['scores'] = (this.scores.deltaOrNull! as MapPatchDelta<String, int>)
          .mapEntries(key: (key) => key, value: (value) => value)
          .toWireSteps();
    if (this.counts.isSet)
      wire['counts'] = this.counts.valueOrNull?.map(
        (key, value) => MapEntry(ZorphyPatchWire.mapKeyOf(key), value),
      );
    if (this.counts.isDelta)
      wire['counts'] = (this.counts.deltaOrNull! as MapPatchDelta<int, int>)
          .mapEntries(key: (key) => key, value: (value) => value)
          .toWireSteps();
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
    if (this.statusLabels.isDelta)
      wire['statusLabels'] =
          (this.statusLabels.deltaOrNull!
                  as MapPatchDelta<String, PatchProbeStatus>)
              .mapEntries(
                key: (key) => key,
                value: (value) => EnumName(value).name,
              )
              .toWireSteps();
    if (this.statusSet.isSet)
      wire['statusSet'] = (() {
        final _src = this.statusSet.valueOrNull?.map(
          (element) => EnumName(element).name,
        );
        if (_src == null) return null;
        final _l = List<Object?>.of(_src, growable: false);
        _l.sort();
        return _l;
      })();
    if (this.statusSet.isDelta)
      wire['statusSet'] =
          (this.statusSet.deltaOrNull! as SetPatchDelta<PatchProbeStatus>)
              .mapElements((element) => EnumName(element).name)
              .toWire();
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
    if (this.nestedStatuses.isDelta)
      wire['nestedStatuses'] =
          (this.nestedStatuses.deltaOrNull!
                  as MapPatchDelta<String, List<PatchProbeStatus>>)
              .mapEntries(
                key: (key) => key,
                value: (value) =>
                    value.map((element) => EnumName(element).name).toList(),
              )
              .toWireSteps();
    if (this.statusKeys.isSet)
      wire['statusKeys'] = this.statusKeys.valueOrNull?.map(
        (key, value) => MapEntry(EnumName(key).name, value),
      );
    if (this.statusKeys.isDelta)
      wire['statusKeys'] =
          (this.statusKeys.deltaOrNull!
                  as MapPatchDelta<PatchProbeStatus, String>)
              .mapEntries(
                key: (key) => EnumName(key).name,
                value: (value) => value,
              )
              .toWireSteps();
    if (this.offers.isSet)
      wire['offers'] = this.offers.valueOrNull
          ?.map((element) => element)
          .toList();
    if (this.offers.isDelta)
      wire['offers'] = (this.offers.deltaOrNull! as ListPatchDelta<ProbeOffer>)
          .mapElements((element) => element)
          .toWire();
    if (this.duration.isSet)
      wire['duration'] = this.duration.valueOrNull?.inMicroseconds;
    if (this.bytes.isSet)
      wire['bytes'] = ZorphyPatchWire.base64Of(this.bytes.valueOrNull);
    if (this.link.isSet) wire['link'] = this.link.valueOrNull?.toString();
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
    final patch_id = previous.id != next.id
        ? PatchValue<String>.set(next.id)
        : const PatchValue<String>.unchanged();
    final patch_title = previous.title != next.title
        ? PatchValue<String>.set(next.title)
        : const PatchValue<String>.unchanged();
    final patch_tags = !zorphyCollectionEquals(previous.tags, next.tags)
        ? PatchValue<List<String>>.set(next.tags)
        : const PatchValue<List<String>>.unchanged();
    final patch_scores = !zorphyCollectionEquals(previous.scores, next.scores)
        ? PatchValue<Map<String, int>>.delta(
            MapPatchDelta.diff(previous.scores, next.scores),
          )
        : const PatchValue<Map<String, int>>.unchanged();
    final patch_counts = !zorphyCollectionEquals(previous.counts, next.counts)
        ? PatchValue<Map<int, int>>.delta(
            MapPatchDelta.diff(previous.counts, next.counts),
          )
        : const PatchValue<Map<int, int>>.unchanged();
    final patch_status = previous.status != next.status
        ? PatchValue<PatchProbeStatus>.set(next.status)
        : const PatchValue<PatchProbeStatus>.unchanged();
    final patch_address = previous.address != next.address
        ? PatchValue<ProbeAddress>.set(next.address)
        : const PatchValue<ProbeAddress>.unchanged();
    final patch_previousAddress =
        previous.previousAddress != next.previousAddress
        ? PatchValue<ProbeAddress?>.set(next.previousAddress)
        : const PatchValue<ProbeAddress?>.unchanged();
    final patch_statuses =
        !zorphyCollectionEquals(previous.statuses, next.statuses)
        ? PatchValue<List<PatchProbeStatus>>.set(next.statuses)
        : const PatchValue<List<PatchProbeStatus>>.unchanged();
    final patch_statusLabels =
        !zorphyCollectionEquals(previous.statusLabels, next.statusLabels)
        ? PatchValue<Map<String, PatchProbeStatus>>.delta(
            MapPatchDelta.diff(previous.statusLabels, next.statusLabels),
          )
        : const PatchValue<Map<String, PatchProbeStatus>>.unchanged();
    final patch_statusSet =
        !zorphyCollectionEquals(previous.statusSet, next.statusSet)
        ? PatchValue<Set<PatchProbeStatus>>.delta(
            SetPatchDelta.diff(previous.statusSet, next.statusSet),
          )
        : const PatchValue<Set<PatchProbeStatus>>.unchanged();
    final patch_optionalStatus = previous.optionalStatus != next.optionalStatus
        ? PatchValue<PatchProbeStatus?>.set(next.optionalStatus)
        : const PatchValue<PatchProbeStatus?>.unchanged();
    final patch_nestedStatuses =
        !zorphyCollectionEquals(previous.nestedStatuses, next.nestedStatuses)
        ? PatchValue<Map<String, List<PatchProbeStatus>>>.delta(
            MapPatchDelta.diff(previous.nestedStatuses, next.nestedStatuses),
          )
        : const PatchValue<Map<String, List<PatchProbeStatus>>>.unchanged();
    final patch_statusKeys =
        !zorphyCollectionEquals(previous.statusKeys, next.statusKeys)
        ? PatchValue<Map<PatchProbeStatus, String>>.delta(
            MapPatchDelta.diff(previous.statusKeys, next.statusKeys),
          )
        : const PatchValue<Map<PatchProbeStatus, String>>.unchanged();
    final patch_offers = !zorphyCollectionEquals(previous.offers, next.offers)
        ? PatchValue<List<ProbeOffer>>.delta(
            ListPatchDelta.diffKeyed(
              previous.offers,
              next.offers,
              keyOf: (element) => element.principalKey,
            ),
          )
        : const PatchValue<List<ProbeOffer>>.unchanged();
    final patch_duration = previous.duration != next.duration
        ? PatchValue<Duration?>.set(next.duration)
        : const PatchValue<Duration?>.unchanged();
    final patch_bytes = previous.bytes != next.bytes
        ? PatchValue<Uint8List?>.set(next.bytes)
        : const PatchValue<Uint8List?>.unchanged();
    final patch_link = previous.link != next.link
        ? PatchValue<Uri?>.set(next.link)
        : const PatchValue<Uri?>.unchanged();
    return PatchProbePatch(
      id: patch_id,
      title: patch_title,
      tags: patch_tags,
      scores: patch_scores,
      counts: patch_counts,
      status: patch_status,
      address: patch_address,
      previousAddress: patch_previousAddress,
      statuses: patch_statuses,
      statusLabels: patch_statusLabels,
      statusSet: patch_statusSet,
      optionalStatus: patch_optionalStatus,
      nestedStatuses: patch_nestedStatuses,
      statusKeys: patch_statusKeys,
      offers: patch_offers,
      duration: patch_duration,
      bytes: patch_bytes,
      link: patch_link,
    );
  }

  static ZorphyBoundaryResult<PatchProbePatch> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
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
        if (rawValue is Map) {
          final decoded = ZorphyPatchWire.mapValue<String, int>(
            rawValue,
            '$prefix/scores',
            violations,
            decodeKey: (key, keyPath, violations) =>
                ZorphyPatchWire.as<String>(key, keyPath, violations),
            decodeValue: (entry, entryPath, violations) =>
                ZorphyPatchWire.as<int>(entry, entryPath, violations),
          );
          return decoded == null
              ? null
              : PatchValue<Map<String, int>>.set(decoded);
        }
        if (rawValue is List) {
          final decoded = ZorphyPatchWire.mapDelta<String, int>(
            rawValue,
            '$prefix/scores',
            violations,
            decodeKey: (key, keyPath, violations) =>
                ZorphyPatchWire.as<String>(key, keyPath, violations),
            decodeValue: (entry, entryPath, violations) =>
                ZorphyPatchWire.as<int>(entry, entryPath, violations),
          );
          return decoded == null
              ? null
              : PatchValue<Map<String, int>>.delta(decoded);
        }
        violations.add(
          FieldViolation(
            path: '$prefix/scores',
            expected: 'Map<Object?, Object?> or a map delta',
            actual: ZorphyPatchWire.describe(rawValue),
          ),
        );
        return null;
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
        if (rawValue is Map) {
          final decoded = ZorphyPatchWire.mapValue<int, int>(
            rawValue,
            '$prefix/counts',
            violations,
            decodeKey: (key, keyPath, violations) =>
                ZorphyPatchWire.mapKey<int>(key, keyPath, violations),
            decodeValue: (entry, entryPath, violations) =>
                ZorphyPatchWire.as<int>(entry, entryPath, violations),
          );
          return decoded == null
              ? null
              : PatchValue<Map<int, int>>.set(decoded);
        }
        if (rawValue is List) {
          final decoded = ZorphyPatchWire.mapDelta<int, int>(
            rawValue,
            '$prefix/counts',
            violations,
            decodeKey: (key, keyPath, violations) =>
                ZorphyPatchWire.mapKey<int>(key, keyPath, violations),
            decodeValue: (entry, entryPath, violations) =>
                ZorphyPatchWire.as<int>(entry, entryPath, violations),
          );
          return decoded == null
              ? null
              : PatchValue<Map<int, int>>.delta(decoded);
        }
        violations.add(
          FieldViolation(
            path: '$prefix/counts',
            expected: 'Map<Object?, Object?> or a map delta',
            actual: ZorphyPatchWire.describe(rawValue),
          ),
        );
        return null;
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
          mode: mode,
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
                mode: mode,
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
        if (rawValue is Map) {
          final decoded = ZorphyPatchWire.mapValue<String, PatchProbeStatus>(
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
                  mode: mode,
                ),
          );
          return decoded == null
              ? null
              : PatchValue<Map<String, PatchProbeStatus>>.set(decoded);
        }
        if (rawValue is List) {
          final decoded = ZorphyPatchWire.mapDelta<String, PatchProbeStatus>(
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
                  mode: mode,
                ),
          );
          return decoded == null
              ? null
              : PatchValue<Map<String, PatchProbeStatus>>.delta(decoded);
        }
        violations.add(
          FieldViolation(
            path: '$prefix/statusLabels',
            expected: 'Map<Object?, Object?> or a map delta',
            actual: ZorphyPatchWire.describe(rawValue),
          ),
        );
        return null;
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
        if (rawValue is List) {
          final decoded = ZorphyPatchWire.setValue<PatchProbeStatus>(
            rawValue,
            '$prefix/statusSet',
            violations,
            strict: mode == ZorphyWireMode.strict,
            decodeElement: (element, elementPath, violations) =>
                ZorphyPatchWire.enumByName<PatchProbeStatus>(
                  PatchProbeStatus.values,
                  element,
                  elementPath,
                  violations,
                  mode: mode,
                ),
          );
          return decoded == null
              ? null
              : PatchValue<Set<PatchProbeStatus>>.set(decoded);
        }
        if (rawValue is Map) {
          final decoded = ZorphyPatchWire.setDelta<PatchProbeStatus>(
            rawValue,
            '$prefix/statusSet',
            violations,
            (element, elementPath, violations) =>
                ZorphyPatchWire.enumByName<PatchProbeStatus>(
                  PatchProbeStatus.values,
                  element,
                  elementPath,
                  violations,
                  mode: mode,
                ),
          );
          return decoded == null
              ? null
              : PatchValue<Set<PatchProbeStatus>>.delta(decoded);
        }
        violations.add(
          FieldViolation(
            path: '$prefix/statusSet',
            expected: 'Set<Object?> or a set delta',
            actual: ZorphyPatchWire.describe(rawValue),
          ),
        );
        return null;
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
              mode: mode,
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
        if (rawValue is Map) {
          final decoded =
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
                            mode: mode,
                          ),
                    ),
              );
          return decoded == null
              ? null
              : PatchValue<Map<String, List<PatchProbeStatus>>>.set(decoded);
        }
        if (rawValue is List) {
          final decoded =
              ZorphyPatchWire.mapDelta<String, List<PatchProbeStatus>>(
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
                            mode: mode,
                          ),
                    ),
              );
          return decoded == null
              ? null
              : PatchValue<Map<String, List<PatchProbeStatus>>>.delta(decoded);
        }
        violations.add(
          FieldViolation(
            path: '$prefix/nestedStatuses',
            expected: 'Map<Object?, Object?> or a map delta',
            actual: ZorphyPatchWire.describe(rawValue),
          ),
        );
        return null;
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
        if (rawValue is Map) {
          final decoded = ZorphyPatchWire.mapValue<PatchProbeStatus, String>(
            rawValue,
            '$prefix/statusKeys',
            violations,
            decodeKey: (key, keyPath, violations) =>
                ZorphyPatchWire.enumByName<PatchProbeStatus>(
                  PatchProbeStatus.values,
                  key,
                  keyPath,
                  violations,
                  mode: mode,
                ),
            decodeValue: (entry, entryPath, violations) =>
                ZorphyPatchWire.as<String>(entry, entryPath, violations),
          );
          return decoded == null
              ? null
              : PatchValue<Map<PatchProbeStatus, String>>.set(decoded);
        }
        if (rawValue is List) {
          final decoded = ZorphyPatchWire.mapDelta<PatchProbeStatus, String>(
            rawValue,
            '$prefix/statusKeys',
            violations,
            decodeKey: (key, keyPath, violations) =>
                ZorphyPatchWire.enumByName<PatchProbeStatus>(
                  PatchProbeStatus.values,
                  key,
                  keyPath,
                  violations,
                  mode: mode,
                ),
            decodeValue: (entry, entryPath, violations) =>
                ZorphyPatchWire.as<String>(entry, entryPath, violations),
          );
          return decoded == null
              ? null
              : PatchValue<Map<PatchProbeStatus, String>>.delta(decoded);
        }
        violations.add(
          FieldViolation(
            path: '$prefix/statusKeys',
            expected: 'Map<Object?, Object?> or a map delta',
            actual: ZorphyPatchWire.describe(rawValue),
          ),
        );
        return null;
      })();
    }
    PatchValue<List<ProbeOffer>>? offersValue;
    if (ops != null && ops.containsKey('offers')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['offers'],
        '$prefix/offers',
        violations,
      );
      offersValue = (() {
        if (rawValue is List) {
          final decoded = ZorphyPatchWire.listValue<ProbeOffer>(
            rawValue,
            '$prefix/offers',
            violations,
            (element, elementPath, violations) =>
                ZorphyPatchWire.as<ProbeOffer>(
                  element,
                  elementPath,
                  violations,
                ),
          );
          return decoded == null
              ? null
              : PatchValue<List<ProbeOffer>>.set(decoded);
        }
        if (rawValue is Map) {
          final decoded = ZorphyPatchWire.listDelta<ProbeOffer>(
            rawValue,
            '$prefix/offers',
            violations,
            (element, elementPath, violations) =>
                ZorphyPatchWire.as<ProbeOffer>(
                  element,
                  elementPath,
                  violations,
                ),
          );
          return decoded == null
              ? null
              : PatchValue<List<ProbeOffer>>.delta(decoded);
        }
        violations.add(
          FieldViolation(
            path: '$prefix/offers',
            expected: 'List<Object?> or a list delta',
            actual: ZorphyPatchWire.describe(rawValue),
          ),
        );
        return null;
      })();
    }
    PatchValue<Duration?>? durationValue;
    if (ops != null && ops.containsKey('duration')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['duration'],
        '$prefix/duration',
        violations,
      );
      durationValue = (() {
        if (rawValue == null) return PatchValue<Duration?>.set(null);
        final durationDecoded = ZorphyPatchWire.asDuration(
          rawValue,
          '$prefix/duration',
          violations,
        );
        return durationDecoded == null
            ? null
            : PatchValue<Duration?>.set(durationDecoded);
      })();
    }
    PatchValue<Uint8List?>? bytesValue;
    if (ops != null && ops.containsKey('bytes')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['bytes'],
        '$prefix/bytes',
        violations,
      );
      bytesValue = (() {
        if (rawValue == null) return PatchValue<Uint8List?>.set(null);
        final bytesDecoded = ZorphyPatchWire.asUint8List(
          rawValue,
          '$prefix/bytes',
          violations,
        );
        return bytesDecoded == null
            ? null
            : PatchValue<Uint8List?>.set(bytesDecoded);
      })();
    }
    PatchValue<Uri?>? linkValue;
    if (ops != null && ops.containsKey('link')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['link'],
        '$prefix/link',
        violations,
      );
      linkValue = (() {
        if (rawValue == null) return PatchValue<Uri?>.set(null);
        final linkDecoded = ZorphyPatchWire.asUri(
          rawValue,
          '$prefix/link',
          violations,
        );
        return linkDecoded == null ? null : PatchValue<Uri?>.set(linkDecoded);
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
        offers: offersValue ?? const PatchValue<List<ProbeOffer>>.unchanged(),
        duration: durationValue ?? const PatchValue<Duration?>.unchanged(),
        bytes: bytesValue ?? const PatchValue<Uint8List?>.unchanged(),
        link: linkValue ?? const PatchValue<Uri?>.unchanged(),
      ),
    );
  }
}
// GOLDEN-PATCH-CONTRACT-END
