# tmux system-load measurement

## 1. Method

Compared the script at the issue's stated baseline,
`71864694df2b168256db1998d986cc4704a0c184`, with the current script at
`ba52bf9c72fecabab5d365af6dad3dff206813ca`. The baseline requests one `macmon`
sample with a 1000 ms interval; the current script requests one sample with a
500 ms interval. Seven sequential baseline/current pairs ran on the same
machine, baseline first in each pair. Each measurement included the complete
`system-load` process, including `macmon`, `jq`, and filesystem/battery reads.
Child CPU time is the sum of user and system CPU time reported by
`getrusage(RUSAGE_CHILDREN)` for that invocation.

Host: macOS 27.0.1, arm64; `macmon 0.12.1`; tmux 3.8. The observed tmux
`status-interval` was 15 seconds, with two connected clients. The script was
measured directly; no tmux options, sessions, or clients were changed.

## 2. Results

| Version                           | Samples | Median elapsed | Range         | Median child CPU |
| --------------------------------- | ------: | -------------: | ------------: | ---------------: |
| Baseline, 1000 ms macmon interval | 7       | 1.138 s        | 1.130–1.391 s | 0.102 s          |
| Current, 500 ms macmon interval   | 7       | 0.646 s        | 0.635–1.244 s | 0.113 s          |

The median elapsed time fell by about 43%. Median child CPU increased by 0.011
s; with seven samples and varying live load, that difference is too small to
support a CPU-cost claim. CPU and temperature values changed across samples,
confirming that readings are live and should not be compared as fixed outputs.

To approximate two status invocations arriving together, ran five waves of two
concurrent current-script processes. Pair completion was 0.667–0.683 s, median
0.671 s; both invocations returned complete metric lines in every wave. The host
had two tmux clients during the run, but these were direct process invocations,
not a controlled multi-client tmux refresh experiment.

The existing issue record documents a separate isolated tmux probe with two
attached PTY clients and a timestamp-only status command: over 35 seconds it
observed eight job invocations as four same-second pairs. Pair gaps settled at
5, 10, and 15 seconds after the initial draw. It did not exercise `system-load`
or establish a constant cadence from the first draw. Together, the probes show
why per-client multiplicity matters, but do not substitute for a user-facing
visual trial.

## 3. Decision and limits

Keep the 500 ms sampling interval: this host measured a materially shorter
end-to-end wait, while child CPU remained close to the baseline. The script
still takes about 0.65 s per invocation, so the issue's readability, freshness,
and high-load human tmux trial remains useful. This measurement did not control
thermal state or system load, does not estimate tail latency from seven samples,
and does not establish tmux's per-client refresh scheduling under a controlled
multi-client workload.

`python3 scripts/tmux/test-system-load.py --verbose` exercises the Darwin and
Linux fixtures, including missing/failed macmon and pmset, missing temperature
or battery information, charging output, and malformed or unavailable Linux CPU,
memory, temperature, and disk sources. The workflow runs this suite on every CI
invocation in its Nix CI shell, which supplies Python and jq. These fixture
checks establish parsing behavior, not native macOS/Linux hardware coverage.

## 4. Remaining acceptance

- Human tmux trial: readability, freshness, normal/high load, one/two clients,
  and battery/no-battery behavior.
- Owner decision to keep, revise, or revert the 500 ms interval after that
  trial.
- The issue's original measurement checklist asks for actual tmux refresh
  cadence and useful-metric preference. Existing isolated timestamp probe and
  direct process timings are not evidence of the real `macmon` command's visual
  smoothing or per-client cadence in a live user session.

The merged 500 ms implementation and fixture test-wiring follow-up do not
close these human acceptance items. No live configuration change or tmux reload
was made for these measurements.
