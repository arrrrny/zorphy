import 'dart:typed_data';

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
    this.id = const PatchValue.unchanged(),
    this.title = const PatchValue.unchanged(),
    this.tags = const PatchValue.unchanged(),
    this.scores = const PatchValue.unchanged(),
    this.counts = const PatchValue.unchanged(),
    this.status = const PatchValue.unchanged(),
    this.address = const PatchValue.unchanged(),
    this.previousAddress = const PatchValue.unchanged(),
    this.statuses = const PatchValue.unchanged(),
    this.statusLabels = const PatchValue.unchanged(),
    this.statusSet = const PatchValue.unchanged(),
    this.optionalStatus = const PatchValue.unchanged(),
    this.nestedStatuses = const PatchValue.unchanged(),
    this.statusKeys = const PatchValue.unchanged(),
    this.offers = const PatchValue.unchanged(),
    this.duration = const PatchValue.unchanged(),
    this.bytes = const PatchValue.unchanged(),
    this.link = const PatchValue.unchanged(),
  });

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
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withTitle(String value) {
    return PatchProbePatch(
      id: id,
      title: PatchValue.set(value),
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withTags(List<String> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: PatchValue.set(value),
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withScores(Map<String, int> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: PatchValue.set(value),
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withCounts(Map<int, int> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: PatchValue.set(value),
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withStatus(PatchProbeStatus value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: PatchValue.set(value),
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withAddress(ProbeAddress value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: PatchValue.set(value),
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withPreviousAddress(ProbeAddress? value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: PatchValue.set(value),
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withStatuses(List<PatchProbeStatus> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: PatchValue.set(value),
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withStatusLabels(Map<String, PatchProbeStatus> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: PatchValue.set(value),
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withStatusSet(Set<PatchProbeStatus> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: PatchValue.set(value),
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withOptionalStatus(PatchProbeStatus? value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: PatchValue.set(value),
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withNestedStatuses(
    Map<String, List<PatchProbeStatus>> value,
  ) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: PatchValue.set(value),
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withStatusKeys(Map<PatchProbeStatus, String> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: PatchValue.set(value),
      offers: offers,
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withOffers(List<ProbeOffer> value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: PatchValue.set(value),
      duration: duration,
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withDuration(Duration? value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: PatchValue.set(value),
      bytes: bytes,
      link: link,
    );
  }

  PatchProbePatch withBytes(Uint8List? value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: PatchValue.set(value),
      link: link,
    );
  }

  PatchProbePatch withLink(Uri? value) {
    return PatchProbePatch(
      id: id,
      title: title,
      tags: tags,
      scores: scores,
      counts: counts,
      status: status,
      address: address,
      previousAddress: previousAddress,
      statuses: statuses,
      statusLabels: statusLabels,
      statusSet: statusSet,
      optionalStatus: optionalStatus,
      nestedStatuses: nestedStatuses,
      statusKeys: statusKeys,
      offers: offers,
      duration: duration,
      bytes: bytes,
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
    for (final pointer in id.changedPaths) {
      paths.add(pointer.isEmpty ? '/id' : '/id$pointer');
    }
    for (final pointer in title.changedPaths) {
      paths.add(pointer.isEmpty ? '/title' : '/title$pointer');
    }
    for (final pointer in tags.changedPaths) {
      paths.add(pointer.isEmpty ? '/tags' : '/tags$pointer');
    }
    for (final pointer in scores.changedPaths) {
      paths.add(pointer.isEmpty ? '/scores' : '/scores$pointer');
    }
    for (final pointer in counts.changedPaths) {
      paths.add(pointer.isEmpty ? '/counts' : '/counts$pointer');
    }
    for (final pointer in status.changedPaths) {
      paths.add(pointer.isEmpty ? '/status' : '/status$pointer');
    }
    for (final pointer in address.changedPaths) {
      paths.add(pointer.isEmpty ? '/address' : '/address$pointer');
    }
    for (final pointer in previousAddress.changedPaths) {
      paths.add(
        pointer.isEmpty ? '/previousAddress' : '/previousAddress$pointer',
      );
    }
    for (final pointer in statuses.changedPaths) {
      paths.add(pointer.isEmpty ? '/statuses' : '/statuses$pointer');
    }
    for (final pointer in statusLabels.changedPaths) {
      paths.add(pointer.isEmpty ? '/statusLabels' : '/statusLabels$pointer');
    }
    for (final pointer in statusSet.changedPaths) {
      paths.add(pointer.isEmpty ? '/statusSet' : '/statusSet$pointer');
    }
    for (final pointer in optionalStatus.changedPaths) {
      paths.add(
        pointer.isEmpty ? '/optionalStatus' : '/optionalStatus$pointer',
      );
    }
    for (final pointer in nestedStatuses.changedPaths) {
      paths.add(
        pointer.isEmpty ? '/nestedStatuses' : '/nestedStatuses$pointer',
      );
    }
    for (final pointer in statusKeys.changedPaths) {
      paths.add(pointer.isEmpty ? '/statusKeys' : '/statusKeys$pointer');
    }
    for (final pointer in offers.changedPaths) {
      paths.add(pointer.isEmpty ? '/offers' : '/offers$pointer');
    }
    for (final pointer in duration.changedPaths) {
      paths.add(pointer.isEmpty ? '/duration' : '/duration$pointer');
    }
    for (final pointer in bytes.changedPaths) {
      paths.add(pointer.isEmpty ? '/bytes' : '/bytes$pointer');
    }
    for (final pointer in link.changedPaths) {
      paths.add(pointer.isEmpty ? '/link' : '/link$pointer');
    }
    return paths;
  }

  @override
  PatchProbe apply(covariant PatchProbe target) {
    if (isEmpty) return target;
    return target.copyWith(
      id: id.isUnchanged ? target.id : id.valueOrNull,
      title: title.isUnchanged ? target.title : title.valueOrNull,
      tags: tags.isUnchanged ? target.tags : tags.valueOrNull,
      scores: scores.isUnchanged
          ? target.scores
          : scores.isDelta
          ? scores.deltaOrNull!.apply(target.scores)
          : scores.valueOrNull,
      counts: counts.isUnchanged
          ? target.counts
          : counts.isDelta
          ? counts.deltaOrNull!.apply(target.counts)
          : counts.valueOrNull,
      status: status.isUnchanged ? target.status : status.valueOrNull,
      address: address.isUnchanged ? target.address : address.valueOrNull,
      previousAddress: previousAddress.isUnchanged
          ? target.previousAddress
          : previousAddress.valueOrNull,
      statuses: statuses.isUnchanged ? target.statuses : statuses.valueOrNull,
      statusLabels: statusLabels.isUnchanged
          ? target.statusLabels
          : statusLabels.isDelta
          ? statusLabels.deltaOrNull!.apply(target.statusLabels)
          : statusLabels.valueOrNull,
      statusSet: statusSet.isUnchanged
          ? target.statusSet
          : statusSet.valueOrNull,
      optionalStatus: optionalStatus.isUnchanged
          ? target.optionalStatus
          : optionalStatus.valueOrNull,
      nestedStatuses: nestedStatuses.isUnchanged
          ? target.nestedStatuses
          : nestedStatuses.isDelta
          ? nestedStatuses.deltaOrNull!.apply(target.nestedStatuses)
          : nestedStatuses.valueOrNull,
      statusKeys: statusKeys.isUnchanged
          ? target.statusKeys
          : statusKeys.isDelta
          ? statusKeys.deltaOrNull!.apply(target.statusKeys)
          : statusKeys.valueOrNull,
      offers: offers.isUnchanged
          ? target.offers
          : offers.isDelta
          ? offers.deltaOrNull!.apply(target.offers)
          : offers.valueOrNull,
      duration: duration.isUnchanged ? target.duration : duration.valueOrNull,
      bytes: bytes.isUnchanged ? target.bytes : bytes.valueOrNull,
      link: link.isUnchanged ? target.link : link.valueOrNull,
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
      id: next.id.isUnchanged ? id : next.id,
      title: next.title.isUnchanged ? title : next.title,
      tags: next.tags.isUnchanged ? tags : next.tags,
      scores: next.scores.isUnchanged
          ? scores
          : next.scores.isSet
          ? next.scores
          : scores.isUnchanged
          ? next.scores
          : scores.isDelta
          ? PatchValue.delta(
              scores.deltaOrNull!.compose(next.scores.deltaOrNull!),
            )
          : PatchValue.set(next.scores.deltaOrNull!.apply(scores.valueOrNull!)),
      counts: next.counts.isUnchanged
          ? counts
          : next.counts.isSet
          ? next.counts
          : counts.isUnchanged
          ? next.counts
          : counts.isDelta
          ? PatchValue.delta(
              counts.deltaOrNull!.compose(next.counts.deltaOrNull!),
            )
          : PatchValue.set(next.counts.deltaOrNull!.apply(counts.valueOrNull!)),
      status: next.status.isUnchanged ? status : next.status,
      address: next.address.isUnchanged ? address : next.address,
      previousAddress: next.previousAddress.isUnchanged
          ? previousAddress
          : next.previousAddress,
      statuses: next.statuses.isUnchanged ? statuses : next.statuses,
      statusLabels: next.statusLabels.isUnchanged
          ? statusLabels
          : next.statusLabels.isSet
          ? next.statusLabels
          : statusLabels.isUnchanged
          ? next.statusLabels
          : statusLabels.isDelta
          ? PatchValue.delta(
              statusLabels.deltaOrNull!.compose(next.statusLabels.deltaOrNull!),
            )
          : PatchValue.set(
              next.statusLabels.deltaOrNull!.apply(statusLabels.valueOrNull!),
            ),
      statusSet: next.statusSet.isUnchanged ? statusSet : next.statusSet,
      optionalStatus: next.optionalStatus.isUnchanged
          ? optionalStatus
          : next.optionalStatus,
      nestedStatuses: next.nestedStatuses.isUnchanged
          ? nestedStatuses
          : next.nestedStatuses.isSet
          ? next.nestedStatuses
          : nestedStatuses.isUnchanged
          ? next.nestedStatuses
          : nestedStatuses.isDelta
          ? PatchValue.delta(
              nestedStatuses.deltaOrNull!.compose(
                next.nestedStatuses.deltaOrNull!,
              ),
            )
          : PatchValue.set(
              next.nestedStatuses.deltaOrNull!.apply(
                nestedStatuses.valueOrNull!,
              ),
            ),
      statusKeys: next.statusKeys.isUnchanged
          ? statusKeys
          : next.statusKeys.isSet
          ? next.statusKeys
          : statusKeys.isUnchanged
          ? next.statusKeys
          : statusKeys.isDelta
          ? PatchValue.delta(
              statusKeys.deltaOrNull!.compose(next.statusKeys.deltaOrNull!),
            )
          : PatchValue.set(
              next.statusKeys.deltaOrNull!.apply(statusKeys.valueOrNull!),
            ),
      offers: next.offers.isUnchanged
          ? offers
          : next.offers.isSet
          ? next.offers
          : offers.isUnchanged
          ? next.offers
          : offers.isDelta
          ? PatchValue.delta(
              offers.deltaOrNull!.compose(next.offers.deltaOrNull!),
            )
          : PatchValue.set(next.offers.deltaOrNull!.apply(offers.valueOrNull!)),
      duration: next.duration.isUnchanged ? duration : next.duration,
      bytes: next.bytes.isUnchanged ? bytes : next.bytes,
      link: next.link.isUnchanged ? link : next.link,
    );
  }

  @override
  PatchProbePatch invert(PatchProbe before) {
    return PatchProbePatch(
      id: id.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.id),
      title: title.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.title),
      tags: tags.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.tags),
      scores: scores.isUnchanged
          ? const PatchValue.unchanged()
          : scores.isDelta
          ? PatchValue.delta(scores.deltaOrNull!.invert(before.scores))
          : PatchValue.set(before.scores),
      counts: counts.isUnchanged
          ? const PatchValue.unchanged()
          : counts.isDelta
          ? PatchValue.delta(counts.deltaOrNull!.invert(before.counts))
          : PatchValue.set(before.counts),
      status: status.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.status),
      address: address.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.address),
      previousAddress: previousAddress.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.previousAddress),
      statuses: statuses.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.statuses),
      statusLabels: statusLabels.isUnchanged
          ? const PatchValue.unchanged()
          : statusLabels.isDelta
          ? PatchValue.delta(
              statusLabels.deltaOrNull!.invert(before.statusLabels),
            )
          : PatchValue.set(before.statusLabels),
      statusSet: statusSet.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.statusSet),
      optionalStatus: optionalStatus.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.optionalStatus),
      nestedStatuses: nestedStatuses.isUnchanged
          ? const PatchValue.unchanged()
          : nestedStatuses.isDelta
          ? PatchValue.delta(
              nestedStatuses.deltaOrNull!.invert(before.nestedStatuses),
            )
          : PatchValue.set(before.nestedStatuses),
      statusKeys: statusKeys.isUnchanged
          ? const PatchValue.unchanged()
          : statusKeys.isDelta
          ? PatchValue.delta(statusKeys.deltaOrNull!.invert(before.statusKeys))
          : PatchValue.set(before.statusKeys),
      offers: offers.isUnchanged
          ? const PatchValue.unchanged()
          : offers.isDelta
          ? PatchValue.delta(offers.deltaOrNull!.invert(before.offers))
          : PatchValue.set(before.offers),
      duration: duration.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.duration),
      bytes: bytes.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.bytes),
      link: link.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.link),
    );
  }

  @override
  Map<String, Object?> toWire() {
    final wire = <String, Object?>{};
    if (id.isSet) wire['id'] = id.valueOrNull;
    if (title.isSet) wire['title'] = title.valueOrNull;
    if (tags.isSet) {
      wire['tags'] = tags.valueOrNull?.map((element) => element).toList();
    }
    if (scores.isSet) {
      wire['scores'] = scores.valueOrNull?.map(
        (key, value) => MapEntry(key, value),
      );
    }
    if (scores.isDelta) {
      wire['scores'] = (scores.deltaOrNull! as MapPatchDelta<String, int>)
          .mapEntries(key: (key) => key, value: (value) => value)
          .toWireSteps();
    }
    if (counts.isSet) {
      wire['counts'] = counts.valueOrNull?.map(
        (key, value) => MapEntry(ZorphyPatchWire.mapKeyOf(key), value),
      );
    }
    if (counts.isDelta) {
      wire['counts'] = (counts.deltaOrNull! as MapPatchDelta<int, int>)
          .mapEntries(key: (key) => key, value: (value) => value)
          .toWireSteps();
    }
    if (status.isSet) {
      wire['status'] = status.valueOrNull == null
          ? null
          : EnumName(status.valueOrNull!).name;
    }
    if (address.isSet) wire['address'] = address.valueOrNull;
    if (previousAddress.isSet) {
      wire['previousAddress'] = previousAddress.valueOrNull;
    }
    if (statuses.isSet) {
      wire['statuses'] = statuses.valueOrNull
          ?.map((element) => EnumName(element).name)
          .toList();
    }
    if (statusLabels.isSet) {
      wire['statusLabels'] = statusLabels.valueOrNull?.map(
        (key, value) => MapEntry(key, EnumName(value).name),
      );
    }
    if (statusLabels.isDelta) {
      wire['statusLabels'] =
          (statusLabels.deltaOrNull! as MapPatchDelta<String, PatchProbeStatus>)
              .mapEntries(
                key: (key) => key,
                value: (value) => EnumName(value).name,
              )
              .toWireSteps();
    }
    if (statusSet.isSet) {
      wire['statusSet'] = statusSet.valueOrNull
          ?.map((element) => EnumName(element).name)
          .toList();
    }
    if (optionalStatus.isSet) {
      wire['optionalStatus'] = optionalStatus.valueOrNull == null
          ? null
          : EnumName(optionalStatus.valueOrNull!).name;
    }
    if (nestedStatuses.isSet) {
      wire['nestedStatuses'] = nestedStatuses.valueOrNull?.map(
        (key, value) => MapEntry(
          key,
          value.map((element) => EnumName(element).name).toList(),
        ),
      );
    }
    if (nestedStatuses.isDelta) {
      wire['nestedStatuses'] =
          (nestedStatuses.deltaOrNull!
                  as MapPatchDelta<String, List<PatchProbeStatus>>)
              .mapEntries(
                key: (key) => key,
                value: (value) =>
                    value.map((element) => EnumName(element).name).toList(),
              )
              .toWireSteps();
    }
    if (statusKeys.isSet) {
      wire['statusKeys'] = statusKeys.valueOrNull?.map(
        (key, value) => MapEntry(EnumName(key).name, value),
      );
    }
    if (statusKeys.isDelta) {
      wire['statusKeys'] =
          (statusKeys.deltaOrNull! as MapPatchDelta<PatchProbeStatus, String>)
              .mapEntries(
                key: (key) => EnumName(key).name,
                value: (value) => value,
              )
              .toWireSteps();
    }
    if (offers.isSet) {
      wire['offers'] = offers.valueOrNull?.map((element) => element).toList();
    }
    if (offers.isDelta) {
      wire['offers'] = (offers.deltaOrNull! as ListPatchDelta<ProbeOffer>)
          .mapElements((element) => element)
          .toWire();
    }
    if (duration.isSet) {
      wire['duration'] = duration.valueOrNull?.inMicroseconds;
    }
    if (bytes.isSet) {
      wire['bytes'] = ZorphyPatchWire.base64Of(bytes.valueOrNull);
    }
    if (link.isSet) wire['link'] = link.valueOrNull?.toString();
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
    final patchId = previous.id != next.id
        ? PatchValue<String>.set(next.id)
        : const PatchValue<String>.unchanged();
    final patchTitle = previous.title != next.title
        ? PatchValue<String>.set(next.title)
        : const PatchValue<String>.unchanged();
    final patchTags = !zorphyCollectionEquals(previous.tags, next.tags)
        ? PatchValue<List<String>>.set(next.tags)
        : const PatchValue<List<String>>.unchanged();
    final patchScores = !zorphyCollectionEquals(previous.scores, next.scores)
        ? PatchValue<Map<String, int>>.delta(
            MapPatchDelta.diff(previous.scores, next.scores),
          )
        : const PatchValue<Map<String, int>>.unchanged();
    final patchCounts = !zorphyCollectionEquals(previous.counts, next.counts)
        ? PatchValue<Map<int, int>>.delta(
            MapPatchDelta.diff(previous.counts, next.counts),
          )
        : const PatchValue<Map<int, int>>.unchanged();
    final patchStatus = previous.status != next.status
        ? PatchValue<PatchProbeStatus>.set(next.status)
        : const PatchValue<PatchProbeStatus>.unchanged();
    final patchAddress = previous.address != next.address
        ? PatchValue<ProbeAddress>.set(next.address)
        : const PatchValue<ProbeAddress>.unchanged();
    final patchPreviousaddress =
        previous.previousAddress != next.previousAddress
        ? PatchValue<ProbeAddress?>.set(next.previousAddress)
        : const PatchValue<ProbeAddress?>.unchanged();
    final patchStatuses =
        !zorphyCollectionEquals(previous.statuses, next.statuses)
        ? PatchValue<List<PatchProbeStatus>>.set(next.statuses)
        : const PatchValue<List<PatchProbeStatus>>.unchanged();
    final patchStatuslabels =
        !zorphyCollectionEquals(previous.statusLabels, next.statusLabels)
        ? PatchValue<Map<String, PatchProbeStatus>>.delta(
            MapPatchDelta.diff(previous.statusLabels, next.statusLabels),
          )
        : const PatchValue<Map<String, PatchProbeStatus>>.unchanged();
    final patchStatusset =
        !zorphyCollectionEquals(previous.statusSet, next.statusSet)
        ? PatchValue<Set<PatchProbeStatus>>.set(next.statusSet)
        : const PatchValue<Set<PatchProbeStatus>>.unchanged();
    final patchOptionalstatus = previous.optionalStatus != next.optionalStatus
        ? PatchValue<PatchProbeStatus?>.set(next.optionalStatus)
        : const PatchValue<PatchProbeStatus?>.unchanged();
    final patchNestedstatuses =
        !zorphyCollectionEquals(previous.nestedStatuses, next.nestedStatuses)
        ? PatchValue<Map<String, List<PatchProbeStatus>>>.delta(
            MapPatchDelta.diff(previous.nestedStatuses, next.nestedStatuses),
          )
        : const PatchValue<Map<String, List<PatchProbeStatus>>>.unchanged();
    final patchStatuskeys =
        !zorphyCollectionEquals(previous.statusKeys, next.statusKeys)
        ? PatchValue<Map<PatchProbeStatus, String>>.delta(
            MapPatchDelta.diff(previous.statusKeys, next.statusKeys),
          )
        : const PatchValue<Map<PatchProbeStatus, String>>.unchanged();
    final patchOffers = !zorphyCollectionEquals(previous.offers, next.offers)
        ? PatchValue<List<ProbeOffer>>.delta(
            ListPatchDelta.diffKeyed(
              previous.offers,
              next.offers,
              keyOf: (element) => element.principalKey,
            ),
          )
        : const PatchValue<List<ProbeOffer>>.unchanged();
    final patchDuration = previous.duration != next.duration
        ? PatchValue<Duration?>.set(next.duration)
        : const PatchValue<Duration?>.unchanged();
    final patchBytes = previous.bytes != next.bytes
        ? PatchValue<Uint8List?>.set(next.bytes)
        : const PatchValue<Uint8List?>.unchanged();
    final patchLink = previous.link != next.link
        ? PatchValue<Uri?>.set(next.link)
        : const PatchValue<Uri?>.unchanged();
    return PatchProbePatch(
      id: patchId,
      title: patchTitle,
      tags: patchTags,
      scores: patchScores,
      counts: patchCounts,
      status: patchStatus,
      address: patchAddress,
      previousAddress: patchPreviousaddress,
      statuses: patchStatuses,
      statusLabels: patchStatuslabels,
      statusSet: patchStatusset,
      optionalStatus: patchOptionalstatus,
      nestedStatuses: patchNestedstatuses,
      statusKeys: patchStatuskeys,
      offers: patchOffers,
      duration: patchDuration,
      bytes: patchBytes,
      link: patchLink,
    );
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
