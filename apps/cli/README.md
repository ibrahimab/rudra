# Rudra CLI

From the repository root, with the authorized macOS host running, use
`./rudra scan /path/to/fixture` for a readable, disposable test directory.
Redirect output for a plain report. Use Up and Down to inspect the ranking
and Q to quit. See the [interactive scan guide](../../docs/DEVELOPMENT.md#363-interactive-scan-and-direct-pruning)
for pruning review, confirmation and current platform safeguards.

The CLI renders sampled progress, throughput and operational issues without
opening a telemetry reporter. The product command uses the authoritative
ranking when it becomes available and skips stale active samples at that
boundary. The existing largest-files playground explicitly joins both local
slices for its terminal summary after stopping the measurement clock. Progress remains indeterminate when the total
is unknown. Diagnostic locations are bounded. Review coverage and ranking
completeness independently. Debugging and development commands are separate
from ordinary product observation. No debug environment variable is required.

See [Epic 9](../../docs/epics/rudra-epic-9-publication-and-observation.md)
for the connected observation model.
