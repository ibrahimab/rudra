# Observation dispatch performance experiment

**Date:** 2026-12-25  
**Status:** Historical experiment completed. See [production measurements](observation-production-benchmarks.md)
**Repository context:** `feat/telemetry`

## Purpose

Evaluate the cost of distributing millions of filesystem observations to independent consumers and determine whether generic, demand-driven publication can scale without coupling producers to consumers or visiting unrelated subscribers.

## Environment and methodology

The experiments were executed on the developer's Apple M1 MacBook Pro using Dart JIT (`dart run`) and AOT (`dart compile exe`). Each scenario used 4,311,309 publications, three warmup runs and five measured runs. Results below are medians in milliseconds.

A preconstructed immutable synthetic filesystem entry was reused. Matching consumers incremented a count and accumulated its size. Registration and result validation occurred outside the measured interval. Unrelated consumers were registered for an inspection-issue type and validated to have received no entries.

## Experiment 1: Consumer multiplier

| Consumers | Invocations | JIT (ms) | AOT (ms) |
|---:|---:|---:|---:|
| 0 | 0 | 3.535 | 19.340 |
| 1 | 4,311,309 | 34.275 | 51.813 |
| 2 | 8,622,618 | 67.013 | 81.098 |
| 4 | 17,245,236 | 131.590 | 144.139 |
| 8 | 34,490,472 | 263.910 | 270.365 |
| 16 | 68,980,944 | 537.266 | 523.364 |
| 32 | 137,961,888 | 1059.938 | 1064.263 |

The synthetic workload scales approximately linearly. The marginal AOT cost estimated between zero and 32 consumers is 7.57 ns per invocation, including the simple consumer computation. The multiplier alone does not justify batching, parallelism or merging independent responsibilities.

## Experiments 2 and 3: Dispatch strategies

Four strategies were compared:

- **Direct:** precomposed list of matching consumers.
- **Filtered:** visit every subscriber and perform a runtime type test.
- **Typed:** index subscriptions by exact generic type, resolving the registry on every publication.
- **Channel:** resolve a typed channel once; publish directly to its live subscriber list.

Experiment 2 compared the first three strategies. Experiment 3 retained those controls and introduced the channel. The complete final comparison follows.

### JIT medians (ms)

| Matching | Unrelated | Direct | Filtered | Typed | Channel |
|---:|---:|---:|---:|---:|---:|
| 0 | 0 | 24.077 | 23.986 | 67.385 | 24.209 |
| 1 | 0 | 55.988 | 96.260 | 157.554 | 61.745 |
| 4 | 0 | 164.259 | 317.966 | 270.803 | 182.339 |
| 32 | 0 | 1202.192 | 2429.628 | 1301.610 | 1335.023 |
| 0 | 32 | 23.773 | 1495.796 | 67.971 | 24.618 |
| 1 | 31 | 56.862 | 1511.894 | 159.576 | 62.378 |
| 2 | 30 | 92.449 | 1556.722 | 194.621 | 101.207 |
| 4 | 28 | 163.133 | 1608.894 | 268.074 | 182.027 |
| 4 | 128 | 164.167 | 6163.944 | 269.250 | 182.463 |

### AOT medians (ms)

| Matching | Unrelated | Direct | Filtered | Typed | Channel |
|---:|---:|---:|---:|---:|---:|
| 0 | 0 | 19.164 | 19.419 | 41.186 | 48.692 |
| 1 | 0 | 49.073 | 100.049 | 163.653 | 83.799 |
| 4 | 0 | 143.863 | 281.621 | 339.174 | 178.330 |
| 32 | 0 | 1061.739 | 2002.332 | 1929.507 | 1090.325 |
| 0 | 32 | 19.189 | 1121.559 | 41.384 | 48.682 |
| 1 | 31 | 49.015 | 1160.097 | 164.348 | 84.022 |
| 2 | 30 | 81.567 | 1181.475 | 224.287 | 115.372 |
| 4 | 28 | 143.008 | 1246.926 | 337.693 | 179.307 |
| 4 | 128 | 143.548 | 4540.206 | 331.424 | 180.339 |

## Findings

- With four matching and 128 unrelated subscribers, the AOT channel is 25.18 times as fast as runtime filtering and takes 45.59% less time than per-publication typed lookup.
- In that scenario, the channel adds 36.791 ms relative to direct composition, or approximately 8.53 ns per publication.
- With four matching subscribers, increasing unrelated subscribers from zero to 128 changes AOT channel time from 178.330 to 180.339 ms. The small difference may reflect measurement variability.
- With 32 matching subscribers, the AOT channel is 2.69% slower than direct composition across 137,961,888 consumer invocations.
- The channel is not fastest in every scenario. In particular, its empty-channel AOT overhead exceeds that of direct composition and typed lookup.
- Lifecycle checks passed in both JIT and AOT: late subscription, cancellation, stable channel identity and resubscription.

## Conclusion

Prefer investigating pre-resolved typed channels as the foundation for generic publication. Resolve routing outside the hot path, retain live subscriptions, deliver existing models by reference within an isolate, and leave mapping, serialization, transport and retention to interested consumers.

Do not optimise away independent consumer invocations merely because their count is large. Eliminate irrelevant delivery and duplicated computation instead. Optional telemetry should consume observations through generic infrastructure rather than own that infrastructure.

These are experimental conclusions, not an accepted production ADR. Exact generic matching is the tested routing policy; polymorphic routing has not been evaluated.

## Limitations and follow-up

The benchmark uses synthetic models and simplified dispatchers, not the complete production SDK. It excludes filesystem I/O, realistic allocation patterns, asynchronous processing, transport, serialization, retention, production lifecycle checks and failure isolation. It does not measure CPU utilisation, allocations, GC or peak memory. Subscription mutation during publication and independent cancellation of duplicate registrations are not covered. No end-to-end speedup has been established.

The original strategies remain in `observation_benchmark.dart`. The later
[decision](decisions/0010-typed-publication-and-observation.md) and
[production measurements](observation-production-benchmarks.md) cover the
implemented guarantees separately. The prototype tables above remain unchanged.

The [asynchronous follow-up](observation-production-benchmarks.md#asynchronous-delivery)
retains these controls and measures admission, independent drains, memory
and CPU contention separately. The prototype tables remain historical.
