# rudra_traversal

Traverse a resolved scope with `FilesystemTraversal.traverse`. Supply
`on_observation` for required, ordered processing with failure propagation.
Supply `events` to share existing entries, inspection issues and the settled
result by exact generic type. Publishers are resolved before iteration.
Queued observers can trail native release. A registry owner calls
`retire()` to stop admission and only awaits `done` when it needs all
subscribers to finish. Traversal never joins them.

The traversal retains responsibility for policies, cancellation, native
release and coverage. Publication cannot authorize a filesystem change.
See [ADR 0009](../../docs/decisions/0009-filesystem-scanning-and-analysis.md)
and [delivery contracts](../../docs/decisions/0010-typed-publication-and-observation.md).
