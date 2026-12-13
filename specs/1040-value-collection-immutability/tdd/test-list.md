# Test List — 1040: value-object collection fields are snapshotted unmodifiable

- [x] A `@ZorphyValue` `Map<String, String>` field initializes with
      `Map<String, String>.unmodifiable(headers)` (DONE)
- [x] A `@ZorphyValue` `List<String>` field initializes with
      `List<String>.unmodifiable(tags)` (DONE)
- [x] A `@ZorphyValue` `Set<int>` field initializes with
      `Set<int>.unmodifiable(codes)` (DONE)
- [x] A NULLABLE `@ZorphyValue` `Map<String, int>?` field stays null for null
      and is otherwise `Map<String, int>.unmodifiable(counters)` (DONE)
- [x] An `@ZorphyEntity` `Map<String, String>` field keeps the mutable
      `Map<String, String>.of(headers)` defensive copy of #284 (DONE)
- [x] The wire-capability matrix, golden and generation suites stay green
      (DONE)
