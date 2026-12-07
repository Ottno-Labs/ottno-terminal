# 0006 — Terminal performance spike

Date: 2026-11-22

## Result so far

The measurements below are exploratory, not acceptance results or a renderer decision. At the
time, they used the then-unmerged SwiftTerm revision `fc9c33a9e9fb3a9eb3db57b3fada7b959fc332f9`,
which is now the pinned revision. The maintainer confirmed verification on 2026-11-23 and the
spike was closed; detailed live measurements were not recorded here.

An offscreen debug-build probe measured the test process's `task_vm_info.phys_footprint` while
retaining 1, 4, then 16 `PaneSession` views at 80×25 cells. Each view received 10,000 identical
70-character ASCII lines. No shell, PTY, live window, or GPU rendering was involved. One warmup
view remained allocated at the baseline; the shared input string was allocated after the baseline.
The two scrollback capacities were measured in separate process runs:

| Retained scrollback | 1 view delta | 4 views delta | 16 views delta |
|---|---:|---:|---:|
| 500 lines | 1.97 MiB | 4.28 MiB | 11.11 MiB |
| 10,000 lines | 9.69 MiB | 36.66 MiB | 144.73 MiB |

Baselines were 7.53 MiB and 7.56 MiB respectively. The final view snapshots contained 525 and
10,001 rows respectively; snapshot allocation occurred after the reported measurements. These
are single samples, not steady-state or peak app-memory measurements. They include the test
process's allocations and the shared input string, and cannot be directly compared with
Terminal.app. They suggest that scrollback capacity warrants measurement in the real app; they
do not establish a default.

Other bounded offscreen probes on this revision exercised parser throughput, sparse Core Graphics
and Metal rendering, programmatic resize, simulated resize coalescing, and PTY streaming across 16
views. None establishes a live frame rate or responsiveness target.

## Measurement limitations

The probes do not establish real-app launch, CPU, memory, binary size, live resize, or rendering
performance compared with Terminal.app. They also do not verify responsiveness under sustained
output or network behavior.
