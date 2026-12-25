# rudra_validation

Pure Dart structured model validation shared by progress, diagnostics and the
SDK. Compose feature-owned rules in a fixed order with
`ValidatorRegistry<T>(rules)`. Call `evaluate(value)` to obtain all issues or
`require_valid(value)` at a mandatory boundary. Unexpected failures propagate.

The SDK re-exports these types. This keeps validation available below the SDK
and preserves common result and exception identities. See
[ADR 0010](../../docs/decisions/0010-typed-publication-and-observation.md).
