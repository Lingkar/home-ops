# Resource requests and limits

Two invariants for every container in `kubernetes/**`:

1. `limits.memory` **equals** `requests.memory`.
2. `limits.cpu` is **never set**.

Both are enforced by `task lint:resources`, which also runs as a pre-commit hook.

## Why

- Memory is not compressible, so a limit above the request only buys the ability to
  get OOM-killed at an unpredictable moment while still being scheduled as if the
  request were the only guarantee. Equal values make the OOM killpoint explicit and
  keep the pod in the Guaranteed class for memory.
- A CPU limit throttles the container once it hits the quota — latency spikes for a
  workload that was never going to die from being slow. Without a limit the kernel
  still schedules fairly, and the request alone carries the capacity signal.

## How to size

Use `docs/krr-rightsizing.md` (KRR `simple`):

- CPU: 95th percentile over the window → `requests.cpu`, no limit.
- Memory: max working set × 1.15, or limit-at-OOM × 1.25 → the single value used for
  both `requests.memory` and `limits.memory`.

KRR's output already satisfies both invariants. Do not "improve" it by widening the
memory limit afterwards; if a workload needs more, raise request and limit together
and record the reason in the commit message (see `chore(mysql): raise memory limit`).

## Bursty workloads

Invariant 1 has one documented exception, for workloads whose memory use is
spiky rather than steady: a low idle baseline with indexing or ML-adjacent
bursts on top. Sizing them request==limit forces a bad choice — a request
large enough to survive the bursts wastes scheduling headroom the rest of the
time, or a limit that survives them OOM-kills the pod at the first spike above
it. The bursty shape splits the two numbers instead:

- `requests.memory`: the 240h maximum working set × 1.15 — what the pod uses
  "normally", bursts included, so scheduling and eviction reflect real use.
- `limits.memory`: the historical OOM point × 1.25 (same rule as "How to
  size") — a ceiling reached only by outliers, well above anything the 240h
  window saw.

This stays safe under memory pressure because the kubelet evicts
request-exceeders first and `oom_score_adj` targets low-request pods: a
bursting container sits above its request only briefly, and when a node really
runs out it is shed before the Guaranteed workloads.

The exception is opt-in per file. Add the repo-relative path to
`scripts/resources-allowlist` with a comment naming the workload and the
measurements behind the split; `task lint:resources` then waives the equality
rule for that file only — the no-cpu-limit rule still applies everywhere. The
first entry is `kubernetes/apps/immich/_base/values.yaml`
(`feat(immich): bursty memory shape for immich-server`): request 1536Mi
(240h max 1205Mi × 1.15), limit 7680Mi (the Oct-2026 OOM at 6144Mi × 1.25).

## Shapes

Raw manifest:

```yaml
resources:
  requests:
    cpu: 100m
    memory: 384Mi
  limits:
    memory: 384Mi
```

Helm values — the shape depends on the chart. Charts that render `resources`
verbatim (`statefulset.resources`, `containers.main.resources`, …) take the block
as-is; charts with a `controllers` library (`common.containers.*`) use the same
keys under each container. Never write `cpu: null` into one of these unless the
chart's own defaults set a CPU limit and you are overriding it — see the caveat
below.

CRDs that carry pod specs (CNPG `Cluster`, `Keycloak`, RabbitMQ clusters, Piraeus
`LinstorSatelliteConfiguration`) follow the same rule on whatever `spec.*.resources`
field they expose.

PV/PVC `resources.requests.storage` is a volume size, not a CPU/memory request;
the linter ignores it.

## The `cpu: null` trap

`limits.cpu: null` is correct only when a chart's **defaults** inject a CPU limit
and you need to cancel it. Charts that render the `resources` map verbatim end up
storing an explicit `null` in the release manifest; drift detection dry-runs that
manifest with server-side apply, where `null` deserialises to a zero quantity and
the API rejects the pod for `must specify memory limit` / invalid CPU, leaving the
HelmRelease stuck on "unable to determine cluster state"
(`fix(zigbee2mqtt): drop null cpu limit`).

If you hit that: drop the key, and only reintroduce it if the chart renders a limit
without it.

## Existing mismatches

When a workload has a memory limit above its request, **raise the request to the
limit** — the limit is the ceiling the workload has been living under, and
lowering it can turn a headroom problem into an OOM. Raising it costs scheduling
headroom on c-01/c-02, so check `kubectl describe node` afterwards for anything
that stops scheduling.

```sh
task lint:resources
```

The linter reads YAML structurally (every map with `requests`/`limits`), so it also
catches Helm values files and vendored manifests. It runs only on files you stage:
Renovate pushes and the stub CI never execute it, so a values file edited by the bot
can still drift.
