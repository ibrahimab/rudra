# Production publication measurements

Measured 25 December 2026 on an Apple M1, macOS arm64, Dart 3.14.0 stable.
The [original experiment](observation-dispatch-experiment.md) remains the
historical control. Its prototype timings do not describe the production
implementation.

## Reproduction

Run from the workspace root after `dart pub get`. Execute one measurement at
a time and let the machine settle between comparisons.

```sh
mkdir -p tmp
dart compile exe observation_benchmark.dart -o tmp/epic9_dispatch
dart compile exe observation_capabilities_benchmark.dart -o tmp/epic9_capabilities
/usr/bin/time -l dart run observation_benchmark.dart direct production
/usr/bin/time -l tmp/epic9_dispatch direct production
dart run observation_capabilities_benchmark.dart
tmp/epic9_capabilities
```

Omit the strategy arguments to include the historical filtered, typed and
channel implementations. The two tables here use three warmups and five timed
runs per scenario. Each run processes 4,311,309 publications or required inputs.
Times are median milliseconds. Both programs use synthetic in-process models.
They do no filesystem traversal, pruning, root scan, IPC or persistent writes.

## Resolved dispatch

The benchmark resolves channels before attaching handlers. Each matching
callback increments a counter and adds the immutable entry size. Each run
checks both values and zero calls to unrelated issue subscribers. Both modes
passed the lifecycle checks for late attachment, cancellation, reuse of an
empty channel and stable identity. Registration and validation are untimed.
Reported visit counts in program output are derived from the strategy.
The source of the production loop verifies there is no registry lookup or
unrelated list traversal.

| Matching | Unrelated | JIT direct | JIT production | AOT direct | AOT production |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 0 | 24.399 | 48.679 | 19.583 | 54.310 |
| 1 | 0 | 60.753 | 99.426 | 50.040 | 143.041 |
| 4 | 0 | 168.780 | 253.132 | 148.668 | 375.561 |
| 32 | 0 | 1229.878 | 1730.520 | 1073.367 | 2590.824 |
| 0 | 32 | 24.237 | 48.092 | 19.779 | 54.410 |
| 1 | 31 | 59.305 | 98.222 | 50.409 | 144.023 |
| 2 | 30 | 95.443 | 149.585 | 81.820 | 225.657 |
| 4 | 28 | 166.966 | 249.867 | 145.929 | 376.693 |
| 4 | 128 | 166.347 | 250.296 | 147.409 | 376.432 |

At four matches, adding 128 unrelated subscribers changed AOT time by
+0.871 ms (0.23%) and JIT time by −2.836 ms (−1.12%). This run shows no
meaningful trend with unrelated registrations. The production loop checks
cancellation, isolates callback errors and detects future-returning handlers.
Its AOT time with 32 matches was 2.41 times direct composition. The original
prototype's 2.69% overhead at 32 matches does not carry over. This experiment
cannot attribute cost to individual checks.

The macOS process high-water RSS over the dispatch matrix was 240,074,752
bytes JIT and 17,137,664 bytes AOT. The JIT process includes tool and runtime
overhead.

## Individual production capabilities

| Scenario | JIT ms | AOT ms | AOT process peak RSS so far, bytes |
| --- | ---: | ---: | ---: |
| SDK mappers installed, no demand | 17.986 | 36.973 | 14,729,216 |
| Progress measuring regular files | 116.427 | 157.558 | 14,991,360 |
| Diagnostics aggregating one recurring issue | 354.600 | 588.042 | 17,907,712 |
| Active live telemetry mapping and draining | 551.798 | 739.165 | 18,546,688 |
| Required collection and largest ten | 168.273 | 79.544 | 18,546,688 |

The separate capability loop uses real models, direct channel method calls
and different compiler call sites. Compare within each table. Inactive
collection asserts that no mapper is attached. Progress checks logical bytes
and finalizes outside the timed interval. Its synchronous loop does not let
periodic timers fire. Diagnostics validates all occurrences of one exact
identity and checks the success channel is empty. The live test verifies
entry reference identity and yields every 64 inputs to drain the default
128-record mailbox. The analysis case reuses one successful observation,
invokes the real ordered collector and verifies the bounded heap's result
size. Ranking correctness on varied entries is covered separately by tests.

Each capability row uses `ProcessInfo.maxRss` after that scenario. The JIT
high-water mark remained 478,117,888 bytes throughout. RSS is cumulative and
includes the VM, compilation and GC effects. It cannot establish per-event
allocation counts or attribute retained bytes to one feature. No allocation
profile or end-to-end scan speedup was measured. Real directory sizes,
metadata creation, timer scheduling, transport latency and native calls can
dominate these dispatch costs.
