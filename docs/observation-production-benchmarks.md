# Production publication measurements

The sections through "Individual production capabilities" preserve the
synchronous measurements. See [asynchronous delivery](#asynchronous-delivery)
for the current contract, costs and reproduction commands.

Measured 25–26 December 2026 on an Apple M1, macOS arm64, Dart 3.14.0 stable.
The [original experiment](observation-dispatch-experiment.md) remains the
historical control. The first production implementation took 2.41 times
direct composition at 32 subscribers. The revised implementation took 1.11
times direct composition on the same workload.

## Historical reproduction

Use the drivers from `042e0a1` for these synchronous results. Current
drivers also join pending work and print separate times. To extract the
earlier driver without changing branches, see [current reproduction](#current-reproduction).

Run from the workspace root after `dart pub get`. Execute one measurement at
a time and let the machine settle between comparisons.

```sh
mkdir -p tmp
dart compile exe observation_benchmark.dart -o tmp/epic9_dispatch
dart compile exe observation_dispatch_cost_benchmark.dart -o tmp/dispatch_cost_probe
dart compile exe observation_capabilities_benchmark.dart -o tmp/epic9_capabilities
/usr/bin/time -l dart run observation_benchmark.dart direct production
/usr/bin/time -l tmp/epic9_dispatch direct production
tmp/dispatch_cost_probe
dart run observation_capabilities_benchmark.dart
tmp/epic9_capabilities
```

Omit the strategy arguments to include the historical filtered, typed and
channel implementations. The dispatch and capability programs use three warmups
and five timed runs per scenario. Each run processes 4,311,309 publications or
required inputs. Times are median milliseconds. The workloads use synthetic
inputs and perform no traversal, pruning, IPC or persistent writes.

To reproduce the earlier channel with the same driver, compile an isolated
copy from the Epic 9 baseline. These commands leave the working tree unchanged.

```sh
baseline=$(mktemp -d)
git show bc92b9b:packages/events/lib/rudra_events.dart > "$baseline/original.dart"
git show 042e0a1:observation_benchmark.dart | sed 's@package:rudra_events/rudra_events.dart@original.dart@' > "$baseline/previous.dart"
dart compile exe "$baseline/previous.dart" -o "$baseline/previous"
/usr/bin/time -l "$baseline/previous" direct production
```

## Isolating the 32-listener overhead

The original AOT median was 2,590.824 ms against 1,073.367 ms direct.
First, separate builds removed individual checks from a temporary copy of
the production loop. These short diagnostic runs used one warmup, three
measured runs and 800,000 publications with 32 matching listeners. The
callbacks were synchronous and successful throughout.

| Temporary AOT variant | Direct ms | Channel ms |
| --- | ---: | ---: |
| Original | 196.313 | 469.179 |
| Remove only the Future check | 196.387 | 472.642 |
| Remove only exception handling | 196.725 | 462.314 |
| Remove only the active flag check | 200.717 | 468.939 |
| Remove all three checks | 199.400 | 454.287 |
| Keep all checks, use growable lists even when empty | 198.182 | 288.668 |
| Keep all checks, use immutable lists and typed records | 200.744 | 220.137 |

Even without all three guards the channel still took 2.28 times direct
composition. Small differences between these short runs are noisy. Removing
guards would sacrifice guarantees while leaving most overhead in place.

### Storage experiment

The [isolated benchmark](../observation_dispatch_cost_benchmark.dart) varies
two factors independently. A mixed field can contain both a constant empty
list and a growable populated list. An immutable field contains a constant
empty list or a populated `List.unmodifiable`. Each element exposes the same
typed callback through a generic class or a Dart record. All four loops omit
delivery policy, rotate order and validate 25,600,000 calls per run. Each
layout gets three warmups and five measurements.

| AOT storage probe | Generic listener class | Typed record |
| --- | ---: | ---: |
| Constant empty and growable populated | 704.567 ms | 585.092 ms |
| Immutable throughout | 445.184 ms | 340.915 ms |

Changing only list storage saved 259.383 ms with the class. Changing only
the element type saved 119.475 ms in the mixed list. Together the changes
reduced this probe's median by 51.6%. The two effects interact, so their
savings cannot simply be added. Compare within this table. It was measured
in a separate session on 26 December with different absolute timings from
the original short runs.

An untimed issue subscriber supplies a second possible callback target.
Without it, AOT specialized every callback to a static call in a preliminary
run. The final probe uses the same indirect closure call as production in
all four variants.

The optimized Dart VM flow graphs for both the probe and production
`_Channel.publish` explain the difference on this SDK.

* With mixed lists, each iteration used `DispatchTableCall` for `List.length`
  and `List.[]`. Consistent immutable storage lets AOT load the invariant
  length before the loop and use `LoadIndexed` directly.
* Reading a function accepting `T` from the generic listener class required
  an `AssertAssignable` on each callback load. A typed record stores the
  function and handle together without that repeated check. The channel's
  argument check still occurs at entry, including for a widened publisher.

To inspect these graphs on the measured SDK, set `DART_SDK` to the Dart SDK
directory and run the following from the workspace. These are VM diagnostic
tools whose flags and generated instructions can change between releases.

```sh
"$DART_SDK/bin/dartaotruntime" "$DART_SDK/bin/snapshots/gen_kernel_aot.dart.snapshot" \
  --platform "$DART_SDK/lib/_internal/vm_platform_product.dill" \
  --packages .dart_tool/package_config.json --aot --target-os macos \
  -o tmp/dispatch.dill observation_benchmark.dart
"$DART_SDK/bin/utils/gen_snapshot" --snapshot_kind=app-aot-elf \
  --elf=tmp/dispatch.aot --print-flow-graph-optimized \
  --print-flow-graph-filter=publish,compose_consumers tmp/dispatch.dill \
  > tmp/dispatch.ir 2>&1
```

For the four controls substitute `observation_dispatch_cost_benchmark.dart`
and the filter `mixed_class,mixed_record,immutable_class,immutable_record`.
The change requires no VM flags in production. Registration and cancellation
construct new immutable snapshots. This can add work on subscriber churn,
which the publication timings exclude. Each in-flight snapshot shares the
same cancellation handle. A cancellation or disposal can therefore suppress
pending delivery even during recursive publication. Failure isolation and
the synchronous callback contract remain in the loop.

## Full production workload

The benchmark resolves channels before attaching handlers. Each matching
callback increments a counter and adds the immutable entry size. Each run
checks both values and zero calls to unrelated issue subscribers. Both modes
passed the lifecycle checks for late attachment, cancellation, reuse of an
empty channel and stable identity. Registration and validation are untimed.
Reported visit counts in program output are derived from the strategy.
The source of the production loop verifies there is no registry lookup or
unrelated list traversal.

Each binary was measured separately on 25 December. The previous binary
used the original events library from `bc92b9b` with the same benchmark
driver. The revised binary used the workspace package. Each includes its
own direct control. The revised binary ran first in this comparison.

| Matching | Unrelated | AOT direct before | AOT previous | AOT direct after | AOT revised | JIT direct after | JIT revised |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 0 | 20.115 | 55.580 | 20.011 | 54.216 | 24.999 | 43.987 |
| 1 | 0 | 51.011 | 148.754 | 49.719 | 95.025 | 60.615 | 102.789 |
| 4 | 0 | 153.026 | 389.647 | 148.288 | 198.384 | 167.674 | 263.193 |
| 32 | 0 | 1100.141 | 2665.476 | 1092.560 | 1209.364 | 1233.225 | 1756.165 |
| 0 | 32 | 19.709 | 55.274 | 19.676 | 54.353 | 23.983 | 43.823 |
| 1 | 31 | 51.281 | 149.035 | 52.312 | 95.478 | 57.322 | 102.423 |
| 2 | 30 | 83.569 | 231.000 | 83.476 | 130.277 | 93.768 | 156.927 |
| 4 | 28 | 147.563 | 390.503 | 150.455 | 202.635 | 167.848 | 259.601 |
| 4 | 128 | 152.819 | 399.410 | 148.526 | 200.968 | 167.603 | 268.585 |

At 32 matches, the repeat of the original implementation took 2.42 times
direct composition. The revised loop took 1.11 times direct, reducing AOT
channel time by 54.6% over 137,961,888 callbacks. The previous five runs
ranged from 2,635.923 to 2,987.952 ms and the revised runs ranged from
1,193.982 to 1,226.262 ms. The gap above the respective direct controls fell
from 1,565.335 to 116.804 ms. Type checking at channel entry and the
per-listener cancellation, exception and Future handling remain in place.

With four matches, adding 128 unrelated subscribers changed AOT time by
+2.584 ms (1.30%) and JIT time by +5.392 ms (2.05%). The unrelated callback
count remained zero. Only the matching channel's snapshot enters the loop.
Empty dispatch and one listener still have appreciable fixed costs compared
with the direct control.

The speedup is specific to AOT. The earlier JIT measurement at 32 matches
was 1,730.520 ms against 1,229.878 ms direct. The revised JIT median was
1.5% higher at 1,756.165 ms, or 1.42 times its own direct baseline.
These separate measurements establish no JIT improvement.

Across the entire direct plus production AOT matrix, the macOS process
instruction count fell from 424,562,835,742 to 226,306,053,322. Peak RSS
was 17,104,896 bytes before and 17,072,128 bytes after. Revised JIT peak
RSS was 240,599,040 bytes including tool and runtime overhead. These
process counters include warmups and validation.

## Individual production capabilities after the change

| Scenario | JIT ms | AOT ms | AOT process peak RSS so far, bytes |
| --- | ---: | ---: | ---: |
| SDK mappers installed, no demand | 17.623 | 33.322 | 14,811,136 |
| Progress measuring regular files | 118.635 | 95.680 | 15,073,280 |
| Diagnostics aggregating one recurring issue | 353.711 | 482.384 | 18,038,784 |
| Active live telemetry mapping and draining | 545.158 | 576.324 | 18,628,608 |
| Required collection and largest ten | 165.513 | 79.308 | 18,628,608 |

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
high-water mark remained 484,343,808 bytes throughout. RSS is cumulative and
includes the VM, compilation and GC effects. It cannot establish per-event
allocation counts or attribute retained bytes to one feature. No allocation
profile or end-to-end scan speedup was measured. Real directory sizes,
metadata creation, timer scheduling, transport latency and native calls can
dominate these dispatch costs.

## Asynchronous delivery

Measured 27 December 2026 on macOS arm64 with Dart 3.14.0. All runs used
the same checkout and machine. No raw target traversal or product scan
speedup is inferred. The optimized synchronous control came directly from
`042e0a1`. Its callback work finished on the producer stack.

### Current reproduction

Run sequentially from the repository root with the workspace resolved.
Use a fresh process for each backlog case. The I/O probe reads the root
`pubspec.yaml`. The others use synthetic inputs. These commands create
local binaries under the ignored `tmp` directory.

```sh
mkdir -p tmp
baseline=$(mktemp -d)
git show 042e0a1:packages/events/lib/rudra_events.dart > "$baseline/previous.dart"
git show 042e0a1:observation_benchmark.dart | sed 's@package:rudra_events/rudra_events.dart@previous.dart@' > "$baseline/control.dart"
dart compile exe "$baseline/control.dart" -o "$baseline/control"
/usr/bin/time -p "$baseline/control" direct production
/usr/bin/time -p dart run "$baseline/control.dart" direct production

dart compile exe observation_benchmark.dart -o tmp/async_dispatch
dart compile exe observation_capabilities_benchmark.dart -o tmp/async_capabilities
dart compile exe observation_dispatch_cost_benchmark.dart -o tmp/async_cost
dart compile exe observation_backlog_benchmark.dart -o tmp/async_backlog
/usr/bin/time -p tmp/async_dispatch direct production
/usr/bin/time -p dart run observation_benchmark.dart direct production
tmp/async_capabilities
dart run observation_capabilities_benchmark.dart
tmp/async_cost
for mode in shared compact separate distinct generate mixed slow io failures discard idle inlineCpu workerCpu copy serialize
do
  /usr/bin/time -p tmp/async_backlog "$mode"
  /usr/bin/time -p dart run observation_backlog_benchmark.dart "$mode"
done
dart --verbose-gc observation_backlog_benchmark.dart generate
dart --verbose-gc observation_backlog_benchmark.dart distinct
```

### Routing and completion

[Dispatch](../observation_benchmark.dart) uses 4,311,309 publications,
three warmups and five measured runs. Numbers below are independently
calculated medians in milliseconds. Producer time includes the loop and
all admission. A synchronous burst prevents callbacks until the producer
returns. Tail includes retirement, scheduling, all callback completions and
the explicit registry join. Total runs from the first admission to that
join. Independent medians need not sum. Registration and validation are
outside the timer. Every run checks counts, accumulated sizes and zero
unrelated calls. The direct control retains synchronous composition.

| Matches | Unrelated | AOT direct | AOT 042e0a1 | AOT producer | AOT tail | AOT total | JIT 042e0a1 | JIT producer | JIT tail | JIT total |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 0 | 19.740 | 53.582 | 50.392 | 0.000 | 50.392 | 42.701 | 42.647 | 0.004 | 42.652 |
| 1 | 0 | 50.316 | 91.197 | 108.150 | 42.478 | 150.628 | 100.008 | 73.348 | 44.893 | 117.870 |
| 4 | 0 | 146.252 | 193.515 | 109.007 | 168.459 | 277.466 | 257.308 | 73.945 | 176.287 | 249.776 |
| 32 | 0 | 1085.900 | 1169.629 | 114.585 | 1295.587 | 1410.938 | 1727.120 | 83.515 | 1399.382 | 1481.806 |
| 0 | 32 | 19.070 | 53.139 | 48.954 | 0.003 | 48.965 | 42.732 | 44.488 | 0.047 | 44.522 |
| 1 | 31 | 48.874 | 91.557 | 103.385 | 41.030 | 144.368 | 99.324 | 74.566 | 44.499 | 119.447 |
| 2 | 30 | 80.860 | 126.008 | 105.086 | 81.272 | 186.388 | 152.271 | 72.488 | 88.684 | 163.080 |
| 4 | 28 | 147.391 | 192.868 | 105.075 | 162.593 | 267.785 | 253.596 | 71.806 | 175.749 | 247.555 |
| 4 | 128 | 142.318 | 195.698 | 105.961 | 162.394 | 268.211 | 253.669 | 73.463 | 176.221 | 249.236 |

At 32 matches, AOT admission occupied 9.8% of the repeated synchronous
control time. Total time **increased 20.6%** over that control and ranged
from 1,406.553 to 1,413.140 ms. A first AOT control run returned 1,170.377 ms.
The table uses the repeat at 1,169.629 ms. JIT total at 32 fell from 1,727.120
to 1,481.806 ms. With one listener even the AOT producer took longer.
The four-match admission delta above the empty loop was about
13.6 ns per publication. That delta includes allocation and GC. Unrelated
subscriptions had no callbacks and affect neither the hot loop nor its
snapshot. Small differences between runs are noisy.

The initial asynchronous prototype consulted the queue for each invocation.
Its 32-match AOT median was 115.593 ms producer, 2,384.482 ms tail and
2,501.033 ms total. Draining a short synchronous run with a local typed
callback while stopping for any returned future reduced the total. Clock
checks every 16 deliveries amortize time reads. Turns yield after roughly
2 ms or 1,024 deliveries, subject to callback and batch granularity. These
are empirical scheduling choices. A single long callback can still block.
The separate 800,000-publication storage control again favored immutable
records (203.262 ms) over mixed lists of generic listeners (441.696 ms).
It omits queuing and lifecycle checks.

Across the full direct plus production matrix, AOT used 35.92 user and
3.09 system seconds in 36.86 seconds elapsed, about 106% of one core
including runtime work. JIT used 37.22 user and 3.03 system in 37.52
seconds elapsed. These process totals include warmup and verification.
The sandbox restricted the additional macOS kernel counters available to
`time -l`. The tables use Dart clocks, `ProcessInfo` and portable `time -p`.

### Capability costs

[Capability measurements](../observation_capabilities_benchmark.dart) use
the same count, warmups and medians. These bursts retain the whole prefix
before draining. The prior live test yielded every 64 inputs. The revised
live case closes collection and waits for stream completion. Progress and
diagnostics include terminal publication. The analysis timing still
isolates required collection and excludes final ranking validation.

| Capability | Earlier AOT | AOT producer | AOT tail | AOT total | JIT producer | JIT tail | JIT total |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Idle collector | 33.322 | 34.748 | 0 | 34.748 | 16.865 | 0 | 16.865 |
| Progress | 95.680 | 91.126 | 70.798 | 160.677 | 44.478 | 93.701 | 138.028 |
| Diagnostics | 482.384 | 91.474 | 468.802 | 560.767 | 45.426 | 364.070 | 409.570 |
| Live telemetry | 576.324 | 91.620 | 561.448 | 653.552 | 44.781 | 643.570 | 689.252 |
| Required largest ten | 79.308 | 78.757 | 0 | 78.757 | 161.025 | 0 | 161.025 |

AOT process peak RSS reached 114,245,632 bytes, versus 18,628,608 bytes
in the synchronous capability session. JIT reached 470,892,544 bytes.
The measured required collector remains cheaper than queuing these
synthetic inputs. Retaining required inputs would also change fail-fast
and cancellation behavior. Keep the existing ordered, awaited path.

### Storage, contention and shutdown

The [backlog driver](../observation_backlog_benchmark.dart) reports a
single fresh-process observation per case, without warmup. Treat these
as diagnostic samples. Each row validates count or identity and expected
loss. Processing spans first callback through the final join, including
waits and overlapping production. Tail runs from producer completion
through the RSS sample, retirement and join. Pending is the peak number
of uncompleted inputs for the instrumented reader, including in-flight
work. RSS is process high-water memory in decimal MB. It includes VM
and GC costs. JIT compilation dominated peak RSS (455–482 MB).

| Case | Inputs | Peak pending AOT | AOT producer ms | Processing ms | Tail ms | Total ms | Peak MB | JIT producer ms | JIT total ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| shared | 4,311,309 | 4,311,309 | 80.501 | 1664.471 | 1664.497 | 1744.998 | 99.35 | 71.031 | 1920.776 |
| compact | 250,000 | 250,000 | 3.333 | 96.882 | 96.890 | 100.223 | 20.25 | 12.069 | 136.385 |
| separate | 250,000 | 250,000 | 127.120 | 102.472 | 102.501 | 229.621 | 108.86 | 91.339 | 127.587 |
| distinct | 250,000 | 250,000 | 102.843 | 100.066 | 100.098 | 202.941 | 121.34 | 111.891 | 250.375 |
| generate | 250,000 | 0 | 54.739 | 0 | 0.009 | 54.748 | 15.86 | 57.411 | 60.311 |
| slow | 32,768 | 32,768 | 9.658 | 0.448 | 0.463 | 10.121 | 28.66 | 21.674 | 29.543 |
| mixed | 32,768 | 32,768 | 9.741 | 0.754 | 0.791 | 10.532 | 28.77 | 21.554 | 30.402 |
| io | 1,024 | 1,024 | 0.330 | 48.127 | 47.863 | 48.193 | 22.56 | 15.028 | 105.859 |
| failures | 32,768 | 32,768 | 9.599 | 2.011 | 2.026 | 11.625 | 28.74 | 21.494 | 30.490 |
| discard | 32,768 | 32,768 | 9.656 | 0.015 | 0.030 | 9.686 | 28.70 | 21.540 | 26.838 |
| idle | 32,768 | 256 | 8.672 | 8.615 | 0.008 | 8.680 | 15.88 | 25.737 | 27.425 |
| inlineCpu | 32,768 | 4,304 | 265.927 | 302.465 | 36.604 | 302.531 | 23.27 | 249.991 | 251.772 |
| workerCpu | 32,768 | 32,512 | 10.743 | 303.918 | 293.239 | 303.982 | 31.69 | 31.018 | 256.189 |
| copy | 32,768 | 768 | 16.303 | 16.284 | 0.046 | 16.349 | 23.07 | 37.748 | 39.179 |
| serialize | 32,768 | 256 | 52.396 | 52.339 | 0.009 | 52.405 | 15.89 | 85.662 | 87.453 |

* The first four cases have 32 readers. The first three reuse one immutable
  object. The separate-list control appends a reference per subscriber and
  uses simple sequential iteration without observer guarantees. It is
  cheaper overall in the short cold JIT comparison, but uses substantially
  more AOT memory. Shared segments cap each contiguous run at 1,023 values,
  with one cursor per matching handle. A full uninterrupted 4,311,309-value
  burst needs 4,215 segments and 134,880 cursors for 32 readers. A changing
  audience, short bursts and alternating types can require many more.
* Distinct entries include paths, file identities, sizes and timestamps.
  The generation control creates the same objects without subscribers.
  The 250,000-entry cap limits development machine exposure. A linear
  extrapolation of the approximately 105 MB peak difference would suggest
  around 1.8 GB at 4.3 million unique entries. This is a risk estimate,
  not a memory guarantee. A separate verbose GC run showed eight main
  isolate scavenges, two concurrent marking starts and two mark sweeps
  for distinct entries, versus 70 scavenges and no mark sweeps for
  generation alone. The maximum logged old-generation use after GC was
  83.3 versus 9.1 MB. GC counts alone obscure survival and promotion.
  No object-by-object allocation profile or destructive exhaustion test ran.
* Slow holds the first callback for a turn. Mixed holds it until a fast
  peer finishes at 10.096 ms AOT. The I/O consumer awaits each file read.
  Failures raises 1,024 isolated errors and still invokes every callback.
  Discard explicitly removes 32,767 pending values from the first callback
  with one counted loss notification. Ordinary AOT registry retirement in
  the large shared case took 3 microseconds. The remaining 1,664 ms was
  spent settling work. Timings near clock resolution are indicative only.
* CPU, copy, serialization, idle and I/O cases yield the producer every 256
  inputs. The CPU cases run the same 4,096 arithmetic steps per seed and
  produce the same checksum. Using `subscribe_batches` with `Isolate.run`
  for 33 batches restored most producer time at the cost of more retained
  inputs and similar total time. The copy probe used 95 AOT batches,
  including isolate startup, sending models and summing their sizes.
  Batch sizes depend on scheduling. The JSON probe round-trips selected
  fields on the consumer isolate. Neither is an IPC throughput prediction.
  Real worker pools may amortize startup but add resource and shutdown
  policy. No worker or serialization is imposed on ordinary delivery.
