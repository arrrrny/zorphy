/// Schema-evolution policy for generated wire codecs.
///
/// A trust boundary that decodes untrusted JSON must decide how to treat keys
/// the target type does not declare. The two policies are opposite ends of the
/// same axis:
///
/// * [tolerant] — an additive unknown key (a newer server schema writing a
///   field this client does not yet know) is IGNORED. The decode succeeds on
///   the declared fields. This is the right default for external API consumers
///   that must keep reading across a rolling schema upgrade.
/// * [strict] — any key the target type does not declare is REJECTED with a
///   [FieldViolation] whose `code` is `'unknown_field'`. This is the right
///   policy at an AI/MCP tool boundary, where a silently-dropped key would
///   hide a contract drift the caller must see.
///
/// The policy is threaded through the generated `fromWire` as the named
/// `mode` parameter; a codec that is not told a mode defaults to [tolerant],
/// the behaviour every wire codec had before modes existed.
enum ZorphyWireMode {
  /// Ignore additive unknown keys from a newer server schema.
  tolerant,

  /// Reject unexpected keys with an `unknown_field` violation.
  strict,
}
