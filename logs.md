# TODO:
- [x] Piraeus - Linstor
- [x] Via VolumeSnapshot recreate PV in different storageclass
- [x] Set-up monitoring stack
- [x] Set-up resource requests and limits for all resources
    - [x] Analysis to what extent we can automate this, e.g. krr -> docker run --net host --rm -t --volume ~/.kube/config:/root/.kube/config robustadev/krr:v1.28.0 python krr.py simple --prometheus-url http://localhost:9090 --mem-min 32 --history-duration 240 --use-oomkill-data
      - Process, automation scope and findings: docs/krr-rightsizing.md
      - c-02 two-node shutdown/restore runbook: docs/c02-shutdown.md
- [x] Fix resources in kube-system
- [x] Remove sops-age from namespaces that don't need it
- [x] Velero back-up snapshots to Cloud
- [x] Velero set-up scheduled backup
- [x] Linstor doesn't delete S3 back-ups when VS is deleted. (multiple open issues found)
- [x] Velero perform full cluster restore -> https://linbit.com/blog/abstracting-persistent-storage-across-environments-with-linbit-sds/
- [x] Fix custom RPI PWM Fan implementation https://github.com/siderolabs/sbc-raspberrypi/issues/58
- [x] Create Velero logic such that specific PV's / PVC's are not included in the (remote) back-up. -> Label PVC: velero.io/exclude-from-backup=true
- [x] Set-up proper MySQL server back-ups
- [x] Set-up PSQL operator for Postgres databases
- [x] Set-up KeyCloak as OIDC issuer
    - [x] Set-up KeyCloak operator
    - [x] https://www.keycloak.org/operator/basic-deployment
        - [x] Set-up PSQL database
    - [/] GitOps rebuild (2026-12-29/30): fresh install; realm `infra`/groups/scopes + OIDC clients (opencode-cli/harbor/forgejo) via OpenTofu (state in Garage `tofu-state`). Clients moved off operator CRs 2026-12-31 — the CRD cannot enforce PKCE or express federated-jwt (keycloak/keycloak#55712). Runbook: docs/keycloak.md. Remaining: `task keycloak:apply`, secret handoff (forgejo sops + Harbor UI re-point), Keycloak users + group memberships.
    - [ ] Drift correction for tofu/keycloak: in-cluster CronJob running `tofu plan` + ntfy notify on a non-empty plan (tofu is manual-run only today; nothing else watches the realm)
- [x] Set-up Harbor OCI registry, public access?
    - [x] first version running
    - [x] Connect to OIDC for authentication and authorization.
        - [x] Add some other groups next to admin
    - [x] Set-up dedicated PSQL database
- [x] Finish nfs-ganesha https://github.com/kubernetes-sigs/nfs-ganesha-server-and-external-provisioner
    - [x] from e.g. the satellite move data to new volume, mount the drbd volume with `mount -o ro /dev/drbd1009 /mnt/pvc`
    - [x] Instead of setting up new storageclass set-up separate nfs-ganesha servers and mount with https://kubernetes.io/docs/concepts/storage/volumes/#nfs
    - [x] Test-out per node shutdown
- [x] Migrate all ssd-lvm-thin-1 -> ssd-lvm-thin-2
- [x] Fix resource requests / limits -> no more OOM's on rpi
- [x] Set application priorities and evictions in case MS-S1 Max shuts down
    - [x] Set-up priority classes
    - [x] Test if it actually works
- [x] Fix Renovate config, separate patch roll-outs and autoupgrades
- [x] Set resources Velero, api-server, scheduler, controller manager
- [x] Sharing of GPU -> removal of amd gpu operator in favour of custom logic for "unsafe" gpu sharing
- [x] Set-up OTEL operator and a collector instance forwarding to loki log storage
    - [x] set-up OTEL operator
    - [x] set-up OTEL collector
        Configure it for collection of logs
- [x] Set-up S3 compatible object storage -> Garage
- [x] Set-up a notification channel https://ntfy.sh/ looks promising
    - [x] Set-up basic credentials
        Admin user has been set-up, default deny-all has been enabled, create an access token for usage from different machines.
        Create a alerting user account with access to specific topics.
        https://docs.ntfy.sh/config/#example-private-instance
- [x] Set-up intrusion detection with Falco
    - [x] Falco has been installed
    - [x] Configure alerting with Falco
- [x] Make sure all daemonsets have a priorityClass set, such that they can always be scheduled.
    The daemonsets which matter now have a priorityClass
- [x] Run a recurring verify on the Kopia back-ups https://kopia.io/docs/advanced/consistency/
        Added a daily shallow kopia verify check
        Added a monthly full kopia verify check
- [x] Run a recurring ZFS check and enable notification from smartctl for disk health (or via prometheus) -> scrutiny?
    https://www.linuxjournal.com/article/6983?page=0%2C1
    The Prometheus smartctl and zfs exporters lack proper release artifacts
    For now will run a recurring ZFS check with a ntfy alert when problems arise.
    For now will run a recurring smartctl check with a ntfy alert when problems arise.
- [x] Set-up alerts for Piraeus, e.g. when a drbdadm resource is out-of-sync
- [x] Set-up Immich
- [x] Set-up barmancloud cnpg backup/restore plugin (needs S3 object storage)
    - [x] Wire `keycloak-system` (`weekly` full + continuous WAL to Hetzner S3): docs/cnpg-backup-restore.md
    - [x] Wire remaining CNPG clusters (`immich`, `harbor-system`, `kagent`) via the shared component
- [x] Netbird health-check
    - Probes on the netbird Deployment use NetBird's own `netbird status --check` (`startup` = management + signal connected and >=1 relay available): startup and readiness at 10s/30s, liveness restarts the container after 10m of disconnection.
    - Alerts `NetbirdPeerNotReady` and `NetbirdRestartLoop` (PrometheusRule in the netbird namespace) go to ntfy; when the restart loop alert fires, a pod restart is the known workaround.

- [x] Set-up proper llm monitoring, including node memory usage
     - node-exporter DRM collector (`--collector.drm`) exports c-02's amdgpu
       GTT as `node_drm_memory_gtt_*`; alerts `C02*` (PrometheusRule
       `c02-memory` in the `llm` namespace) and Grafana dashboard
       `c02-memory` (folder LLM). Details in "c-02 unified memory" below.
- [x] c-02 should take into account correct allocatable memory given unified memory usage of the GPU.
     - Committed 2026-12-13: GTT/TTM capped at 56 GiB (c-02 schematic) and
       kubelet `systemReserved.memory: 52Gi` → allocatable ~71 GiB. Needs a
       c-02 maintenance reboot, and only after gufo runs at 16Gi; see
       "c-02 unified memory" below.
- [/] Go through namespaces and add all missing netpol's, final goal is clusterwide netpol disallowing all traffic.
- [ ] https://github.com/owncloud/ocis -> opencloud ?

- [x] Set-up own git https://code.forgejo.org/forgejo-helm/forgejo-helm
      Forgejo 15.0.12, namespace `forgejo`, on git.buijnsters.com (internal gateway),
      git over SSH via TCPRoute on the gateway's port 22 listener. Runbook: docs/forgejo.md
    - [x] Enable Actions and deploy an act_runner (forgejo-runner v13 + runner-k8s-plugin, jobs as k8s pods; docs/forgejo.md), provide feedback via: https://code.forgejo.org/forgejo/runner/issues/1773
    - [/] OIDC login through keycloak.buijnsters.com (tofu client + chart `gitea.oauth` config committed; verify after `task keycloak:apply` + secret handoff — docs/keycloak.md)
    - [ ] LFS/attachments to Garage S3 instead of the PVC
    - [ ] Mirror home-ops here and wire up Renovate/Forgejo Actions
- [/] Set-up clean-up job for delete PV's with Retain
        Additionally the linstor resource definition might need to be removed including its snapshots.
        Manual runbook added for now: docs/linstor-snapshot-gc.md (also covers orphaned LINSTOR snapshots).
- [ ] FluxCD diffing -> fix pipelines -> flate or konflate: awaiting https://github.com/home-operations/flate/issues/848
- [?] Set-up valkey operator
- [ ] Enable hubble exporting of network traffic to be able visualized in monitoring tools
- [ ] Adding netpol for prometheus target scraping (flux-operator triggers alert atm for being down due to this)
- [x] Switch from ghcr.io/wiremind/wiremind-helm-charts/gateway-api-crds to official gateway-api-crd (if possible)
- [ ] Fix ETCD grafana dashboard
- [/] Set-up netbird
    - [x] tmp set-up with direct deployment
    - [ ] fix the kubernetes-operator + netbird-operator-config charts
- [?] Wordpress updates
    - [ ] Run wordpress as non-root
    - [ ] Migrate from MySQL to MariaDB
- [ ] Set-up Windows on Kubernetes: https://github.com/dockur/windows
- [?] Add interactive Velero bootstrap step to restore from latest found S3 back-up (scripts/bootstrap-apps.sh:334)
- [ ] Velero perform new full cluster restore, remote back-ups are now controlled by Velero data-mover and not by Linstor
- [ ] https://github.com/miniflux/v2/tree/main -> rss feed viewer
- [ ] Make the node shutdown with piraeus compatible with Talos by performing the missing `drbdadm down all` command
- [ ] Add more k8s resources to the otel collector: https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/main/receiver/k8sobjectsreceiver
    - [ ] Decide whether the otel stack clusterrole really needs permissions for (cluster-wide) getting / listing secrets.
- [ ] Schlink, link shortener
- [ ] Posties, social media posting
- [ ] it-tools
- [ ] scrypted NVR camera's
- [ ] Remove `runtime-config: certificates.k8s.io/v1beta1=true` from talos/control-plane/02-cluster.yaml when upgrading to Kubernetes v1.40 (v1beta1 certificates API no longer served)
- [ ] Add otel endpoint for tracing to garage (kubernetes/infra/garage/_base/values.yaml)
- [ ] https://spook.boo/

# Network policy approach:
Start in auditing mode:
- egress allow cluster DNS
- egress allow to world (not including 192.168.68.1/23)
- ingress allow from gateway
- egress deny cross-namespace
- ingress deny cross-namespace

## LLM: Qwen4-35B-A3B on Gufo (UD-Q4_K_XL, DFlash2, vision)
Switched `llm` to the Gufo engine (PR `gufo-org/gufo#1614`, merged
2026-12-04) serving `unsloth/Qwen4-35B-A3B-GGUF` revision
`85a51187d937d87d799be9a10fa30732ee31432c`, quant `UD-Q4_K_XL` (2 shards) with
`mmproj-BF16.gguf` for images. Context started at 262,144 on the shared
128 GiB c-02, was raised to 491,520 (480K) on 2026-12-28, and rebalanced
down to 307,200 (300K) on 2026-12-29 with 4 sessions kept (the model's 1M
maximum stays deferred — see the context sections below). The RAM cache is
capped at 12 GiB instead of Gufo's default auto (up to 32 GiB), with a
separate SSD checkpoint cache on the `gufo-cache` PVC (120 GiB cap, no
max-age); pod memory is request 16 GiB / limit 20 GiB (allowlisted bursty
split, see `scripts/resources-allowlist`). Request bodies are raised to
32 MiB so image payloads are not rejected by Gufo's 8 MiB default.

Speculative decoding switched from the built-in `blk.40` MTP head
(`--speculative mtp`, no sidecar file) to DFlash2 on 2026-12-13:
`--speculative dflash2` plus `--dflash-model`, using drafter
`gufo-org/Qwen4-35B-A3B-DFlash2-GGUF` revision
`66d7eb473e4a26ce6331e7cf78a2551b439e341a` (`Q4_K_M`, 240,356,608 bytes,
sha256 `a03cca1d…`), fetched by the init container next to the target
weights. Upstream benchmarks (2026-12-07, UD-Q4_K_XL): DFlash2 beats the
built-in MTP head by 8–31% on short, code- and tool-call-heavy answers,
while the updated MTP head is ~5–15% faster on summaries of documents
≥30k tokens and ~3% faster at 4 users @ 32K. The drafter was converted
against Unsloth revision `400b9113`; we run `85a51187`, whose 12-07 delta
only touched MTP weights, so it should be compatible — verify below.

### Rollback to MTP

Revert the DFlash2 commit, or just flip the flag back: `--speculative mtp`
and drop `--dflash-model`. No image, PVC or resource change is involved —
the built-in MTP head needs no extra file and works with the existing
target weights at revision `85a51187`. The drafter GGUF (240 MB) may stay
on the PVC after a rollback (inert); only remove it in a later cleanup if
MTP is the permanent choice. If the drafter fails to load or output
regresses against the `85a51187` target, fall back to MTP first and
separately consider bumping the target to Unsloth revision `400b9113`
(new shard-1 sha256, ~24 GB re-download).

### Context raise 262,144 → 491,520 (2026-12-28)

`--context` 262,144 → 491,520 (480K), `--sessions` stays 4. First attempt
262,144 → 524,288 at 4 sessions failed at load: "text runner request-state
claim exceeds state capacity: 4 sessions at 524288-token context need
16781526280 bytes (15.6 GiB) each, but only 31264214400 bytes (29.1 GiB) of
GPU memory is available … at most 1 session fits at this context".
Per-session state is linear in context: demand-mapped K/V 22,528 B/token (the
shared pool) plus fixed state 8,901 B/token + ~304 MB (vision state budget,
indexer keys, pooled block keys, GDN state, rollback rows, DFlash2 ring).
Gufo's `FitSessions` admits N sessions when N × fixed + KV ≤ capacity
(29.1 GiB free GTT after weights): 4 sessions at 524,288 needs 31.69 GB (1.4%
short, refused); 4 at 491,520 needs 29.79 GB (4.7% margin) and shares a
10.3 GiB demand-mapped KV pool (`gufo_shared_state_bytes=11072962560`,
full_context_sessions=1). 3 sessions at 524,288 would fit (14.5% margin) but
the 4th slot was kept. Capacity headroom by session count (this image,
Q4 + DFlash2): 1 → ~960K tokens, 2 → ~720K, 3 → ~576K, 4 → ~517K (4 × 480K
chosen). 1M stays deferred: a single 1M session is refused (full_sessions=0)
under the 56 GiB GTT cap. 512K at 4 sessions needs the GTT cap raised
(56 → 60 GiB schematic + kubelet systemReserved 52 → 56 GiB, installer
rebuild + c-02 reboot in a maintenance window; see `docs/talos-upgrade.md`,
`docs/c02-shutdown.md`).

Demand evidence (14d): prompt p50/p95/p99 = 64K/223K/254K tokens (p99 at 97%
of the old ceiling), `n_tokens_max` peaked at 247,759 without pinning, zero
`length` truncations across 847 requests, zero preemptions, zero OOMKills.
Depth latency is already high (prefill p99 81s, TTFT p99 107s at ~254K).
Concurrency: busy 8.4% of the time, ≥2 sessions 5.1%, ≥3 2.5%, ≥4 1.5%.
GTT peaked at 43.25 GiB of the 56 GiB schematic cap (77%; the pre-cap era
reached 48.9 GiB, so worst-case headroom is ~7 GiB and the
`C02GpuUnifiedMemory*` alerts are the backstop); host working set peaked near
9 GiB of the 16 GiB limit.

Post-rollout (Recreate strategy: brief LLM downtime while the pod reloads):

- [ ] Startup: log shows `event=sessions_share_state sessions=4 context=491520
      full_context_sessions=1 shared_state_bytes=11072962560`; pod Ready within
      the 20-minute startupProbe
- [ ] 1–2 weeks: GTT peak vs the 56 GiB cap, `gufo_shared_state_charged_bytes`
      vs 10.3 GiB, `llamacpp:kv_cache_usage_ratio`, preemptions/deferrals,
      host working set vs 16 GiB, prefill/TTFT latency
- [ ] Only revisit 512K/1M if real demand shows up; 512K needs the GTT cap
      bump, 1M is refused even for one session today

Rollback: revert the commit, or restore `--context 262144` and set the Context
high-water panel in `gufo-inference-dashboard.json` back to 262144 (`--sessions`
stays 4).

- [ ] Confirm `/v1/models` returns `qwen4-35b-a3b`, `Qwen4-35B-A3B`, and the
      `qwen3.8-flash-next` compatibility alias
- [ ] Confirm image input works via `/v1/chat/completions` (PNG data URL)
- [ ] Confirm MTP acceptance > 0 in `/metrics`; greedy output matches baseline
- [ ] After the DFlash2 rollout: server starts with `--speculative dflash2`
      (an unsupported flag combination is a hard startup error, so a
      crashloop is the compatibility test), DFlash2 acceptance > 0 in
      `/metrics`, greedy output identical to the MTP baseline, decode tok/s
      up at 1 and 4 sessions, RSS re-checked
- [ ] Confirm kagent can complete a tool-calling task (Qwen4 tool suites were
      excluded with thinking off; we run `--think on --reasoning-effort high`)
- [ ] Check non-Latin prompts (Cyrillic/Arabic/CJK) for the `ignore_merges`
      tokenizer gap noted in the PR review
- [ ] Measure RSS and decode/prefill at depth; 1M stays deferred until the
      criteria in the context-raise section above are met
- [ ] Verify the new PVC landed on c-02 (`ssd-lvm-thin-1` autoplace with the
      pod's c-02 nodeSelector; check the LINSTOR resource)
- [ ] Remove old `llm-models` 40 GiB PVC in a separate cleanup once stable
- [ ] Keep `llm-model-qwen38-flash-next-iq3-xxs` PVC until Qwen4 is stable

### State pool rebalance 491,520 → 307,200 (2026-12-29)

Root cause of the 2026-12-29 slowness: at `--context 491520` the shared
demand-mapped KV pool was 10.3 GiB (`491,520 × 22,528 B/token` = one full
context). Concurrent long prompts exhausted it: 52 `state_wait_end` events
totalling 5,559 s (~74 % of 7,516 s total queue wait; max 386 s), queue p90
62 s, TTFT p90 151 s. The 8 GiB RAM cache was also below the 11.4 GB needed
for a 491,520 context (`ram_budget_below_context`; 151 `capture_refused`).

`--context` 491,520 → 307,200, `--sessions` stays 4. Gufo's `FitSessions`
at 307,200 gives `full_context_sessions=3` and a shared KV cap of ~17.72 GB
(786,775 KV tokens, ~2.56 full 300K contexts), vs 11.07 GB at 491,520 and
only ~10.56 GB at 409,600 (where `full_context_sessions` drops to 2).
Per-session fixed state is ~3.04 GB at 307,200.

`--cache-ram-bytes` 8 → 12 GiB (`12884901888`) covers a full 300K checkpoint
(~7.1 GB) plus room for other checkpoints. Added the SSD checkpoint tier
`--cache-disk /var/cache/gufo --cache-disk-bytes 128849018880` on a dedicated
128 GiB `gufo-cache` PVC (`ssd-lvm-thin-1`, Velero-excluded); no
`--cache-disk-max-age`, so checkpoints stay until the 120 GiB cap evicts.
The 12 GiB RAM cache holds only ~1.7 full 300K histories, so disk retains
the rest across RAM eviction and restarts; it is checkpoint cache only and
does not increase active-KV concurrency.

Pod memory is `requests 16Gi / limits 20Gi`, split via the bursty-workload
allowlist entry in `scripts/resources-allowlist` (expected working set
~14 GiB under the 16Gi request, 20Gi ceiling).

Post-rollout checks:

- [ ] Startup log: `sessions_share_state sessions=4 context=307200
      full_context_sessions=3 shared_state_bytes≈17724476632`; no
      `ram_budget_below_context`; `cache configured capacity_bytes=12884901888`;
      `load_completed` no longer `disk_cache=off`
- [ ] PVC `gufo-cache` Bound on c-02; request logs show `cache=disk` /
      `cache_disk_hit` after RAM eviction or pod restart
- [ ] 1–2 weeks: `gufo_shared_state_waits_total` flat,
      `gufo_shared_state_charged_bytes / gufo_shared_state_bytes`, queue
      p90/TTFT p90, `capture_refused`, working set vs 20 GiB, c-02 node requests
- [ ] Prompts above 307,200 tokens no longer fit; keep client compaction below
      ~300K

Rollback: revert the commit (context 491520, RAM cache 8589934592, remove
disk flags/mount and `gufo-cache` PVC, request/limit 16Gi both, remove the
allowlist entry and new alerts).

TODO (deferred):

- [ ] 4 simultaneous full 300K contexts need 39.83 GB state vs 31.26 GB
      available (short 8.57 GB): GTT ≥64 GiB minimum, 68 GiB with headroom
      (`amdgpu.gttsize` 65536/69632; `ttm.pages_limit` 16777216/17825792) and
      kubelet `systemReserved.memory` 52 → 60/64 GiB; c-02 request headroom is
      tight (current requests ~61.4 GiB vs ~63.5/~59.5 GiB allocatable); needs
      installer/schematic rebuild + c-02 reboot (`docs/c02-shutdown.md`).

Gufo has no native auth and ignores API keys; `gufo-auth` (Caddy) enforces
`Authorization: Bearer <llm-api-key/API_KEY>` and proxies to `gufo:8080`. The
HTTPRoute still exposes `llm.${SECRET_DOMAIN}` on the internal gateway.
The Gufo image is pinned to
`docker.io/kyuz0/amd-strix-halo-toolboxes:rocm-10.0-gufo@sha256:395cddf…`
(the tag itself is rolling): the 2026-12-13 build of Gufo main
(`a9ef3087…`), which contains Qwen4 DFlash2 support (PRs `#1660`/`#1755`,
merged 2026-12-07 — every `rocm-10.0-gufo` build since 2026-12-08 has it;
Renovate bumps the digest as new builds land). Rollback: revert the
commit; the old llama.cpp deployment and Qwen3.8 PVC are unchanged.

### Cache-tier observability + PVC alert exclusion (2026-12-31)

`gufo-cache` hit 100% (120 GiB `--cache-disk-bytes` cap on a 128 GiB volume;
ext4's root-reserved blocks eat most of the 8 GiB slack), so the chart's
`KubePersistentVolumeFillingUp` (critical, <3% available) fired continuously
since 2026-12-30. That is the designed steady state, not a fault: eviction
runs on admission (`disk_entry_evicted reason=admission`, 771 events/24 h) and
the SSD tier earns its keep — over 24 h, 160 of 539 completed requests
(~30%) restored from disk vs 374 from RAM, 5 misses. Gufo runs as root, so the
reserved blocks stay writable and ENOSPC is not a practical risk while the cap
holds.

Fix: exclude the volume from the alert instead of resizing it.

- `kube-state-metrics.metricLabelsAllowlist: persistentvolumeclaims=*` — the
  filling-up rules already honour `excluded-from-alerts`, but
  `kube_persistentvolumeclaim_labels` was not exported at all.
- `excluded-from-alerts: "true"` label on the `gufo-cache` PVC.
- New "Cache tiers" row in the `gufo-inference` dashboard (Loki-backed; Gufo
  exports no per-tier metrics, only the combined
  `gufo_prefix_cache_*` token counters): requests by tier, request-level hit
  rate, prompt tokens reused per tier, restore latency (max/avg per tier),
  RAM ledger vs the 12 GiB budget, and pressure events
  (`disk_entry_evicted` / `capture_refused`). Uses a new `loki-datasource`
  variable (the provisioned Loki datasource, org `platform`); queries parse
  the gufo request logs with `| logfmt`. Note Loki's `unwrap` keeps the parsed
  labels, so percentiles per se are not available — the panels aggregate with
  `max/avg/sum by (cache)` instead.

Post-rollout checks:

- [ ] KSM rolled; `kube_persistentvolumeclaim_labels{persistentvolumeclaim="gufo-cache",label_excluded_from_alerts="true"} == 1`;
      the gufo-cache `KubePersistentVolumeFillingUp` resolves and other PVCs
      still alert.
- [ ] "Cache tiers" row renders with data (pick the Loki datasource in the
      new variable).
- [ ] Revisit the exclusion if `--cache-disk-bytes`, the PVC size, or the
      eviction behaviour changes.

Rollback: revert the commits — drop the PVC label and the KSM allowlist entry,
and remove the dashboard row + `loki-datasource` variable.

### Disk-only checkpoint cache experiment (`--cache-ram-bytes off`) (2026-12-31)

Free the 12 GiB committed RAM cache (ledger 93% full — `cache_global_ledger_bytes`
≈ 12.03 GB of 12,884,901,888 — and RSS ~14 GiB against the 16Gi request) and
measure gufo's true off-mode footprint. Goals: validate in production that the
SSD tier carries checkpoint capture/restore, get the number for a phase-2
right-size of the pod, and free c-02 scheduler request headroom (node requests
86% of allocatable) as a precondition for a possible GTT raise (separately gated
on demand evidence).

`--cache-ram-bytes off`, NOT `0`: `0` means automatic sizing (half of free RAM at
load, ≤32 GiB) and would commit more, not less. `off` keeps no RAM checkpoints
and commits no cache memory; sessions still reuse their own live state and
`--cache-disk` still works. Documented and tested at the pinned Gufo commit
(`a9ef3087`, `docs/internal/cache.md`) and still on main (v0.46.0). The disk
tier already carries the overflow in production: 63 `cache=disk` restores vs 3
`cache=miss` over Dec 29–31, worst 258,884 tokens in 4,136 ms, 155
`capture_refused` all benign, zero `site=not_persisted`. The RAM budget gates
residency, not admission — over-budget captures go straight to disk
(`CaptureDurable`); `capture_refused` fires only if the disk path itself fails.
Trade-off: `off` drops shared-prefix/branch checkpoints and retained history, so
cross-conversation prefix sharing degrades to disk restores or re-prefill — the
main behavioral risk (kagent tool loops).

Pod resources stay 16Gi req / 20Gi limit: off mode is not zero host memory
(512 MiB disk-capture backing + staging buffer + disk-index metadata), and a
single-variable experiment needs a clean rollback. `scripts/resources-allowlist`
and `docs/krr-rightsizing.md` are untouched until the phase-2 resize.

Post-rollout checks:

- [ ] Startup log: `ram_cache=off capacity_bytes=0`;
      `sessions_share_state sessions=4 context=307200` intact; no crashloop
- [ ] `ram_budget_below_context` WARN at startup is EXPECTED and benign
      (supersedes the Dec-29 checklist item of the same name)
- [ ] 1–2 weeks: zero `capture_refused` with `site=not_persisted` (the only
      "nothing kept" signal); `cache=disk` share and `cache_restore_ms` p95 vs
      the 4.1 s baseline ("Cache tiers" row); token-level prefix hit rate vs
      pre-rollout baseline (disk restores still count as hits)
- [ ] kagent tool-calling tasks still complete end-to-end
- [ ] No OOMKills; record off-mode RSS (`kubectl -n llm top pod`, baseline
      ~14 GiB) and `host_available_mib` (expect +~12 GiB); `gufo-cache` PVC
      fill vs the 120 GiB cap (all captures now land on disk; capacity eviction
      by design)

Rollback: revert the commit → Flux reconciles → back to the 12 GiB RAM cache.
PVC contents preserved; disk checkpoints remain usable.

Phase 2 (separate change): right-size request/limit from the measured working
set (update the allowlist comment and `docs/krr-rightsizing.md`), then keep off
vs a small explicit budget (4–8 GiB middle ground that keeps shared-prefix
checkpoints) vs revert, on hit-rate/latency/kagent evidence.

### PodSecurity baseline constraint
`llm` is not exempt from the cluster-wide PSA default (`enforce: baseline` in
`talos/control-plane/01-admission-control.yaml`). The `gufo` pod therefore
cannot use `hostIPC`, non-default capabilities (`SYS_RESOURCE`), or
`seccompProfile: Unconfined`. It runs with the pod-level `RuntimeDefault`
profile and the container's inherited 8 MiB memlock limit.

If Gufo stalls under memory pressure, the options are:
- add `llm` to the Talos PSA exemption list and restore the cockpit settings
  (`hostIPC: true`, `SYS_RESOURCE` + `ulimit -l unlimited`, and
  `seccompProfile: Unconfined`), then `task talos:apply`;
- move the workload to a dedicated namespace with
  `pod-security.kubernetes.io/enforce: privileged`;
- stay baseline and accept the possible stalls.

Upstream Gufo's own container example does not use `hostIPC` or seccomp
unconfined; only `--ulimit memlock=-1` is recommended. If Gufo reports
shared-memory errors, add a memory-backed `emptyDir` at `/dev/shm` instead of
`hostIPC`.

## c-02 unified memory (Strix Halo GTT)

c-02 is a Strix Halo APU: the GPU maps node RAM through the amdgpu GTT, which
is not charged to the Gufo pod cgroup — kubelet cannot see it, so the
scheduler can overcommit the node without noticing. Sizing from the last 4 h
of live metrics (2026-12-13; the workload is newer than the 10d KRR window):

| Signal | Observed (4 h) |
|---|---:|
| gufo usage peak | 12.43 GiB |
| gufo working set | 5.42 GiB |
| gufo cgroup cache | 7.51 GiB |
| GTT used now / inferred 4 h peak | 42.3 GiB / ~48–49 GiB |

Changes, in rollout order:

1. **Monitoring** — node-exporter `--collector.drm` (the chart appends
   `extraArgs` after its `defaultArgs`, so the filesystem exclusions are
   kept), PrometheusRule `c02-memory` in the `llm` namespace (GTT 90/97%,
   gufo usage vs limit 90/97%, MemAvailable 25/12%, PSI stalled rate, DRM
   collector missing), Grafana dashboard `c02-memory` (folder LLM).
2. **LLM right-size** — gufo memory request/limit 64Gi → 16Gi and
   `--cache-ram-bytes` 16 → 8 GiB (see `docs/krr-rightsizing.md`).
3. **Talos** — the c-02 schematic caps GTT/TTM at 56 GiB
   (`amdgpu.gttsize=57344`, `ttm.pages_limit=14680064`; was 124 GiB) and
   `talos/node/c-02/06-kubelet.yaml` adds kubelet `systemReserved.memory:
   52Gi`, dropping allocatable to ~71 GiB so the scheduler leaves the GTT
   headroom alone. `enforceNodeAllocatable` keeps its default: this only
   lowers allocatable, it does not create an enforcing cgroup.

Rollout order matters: monitoring first, then the gufo right-size via Flux,
and only once gufo runs at 16Gi apply the Talos changes — with
`systemReserved: 52Gi` (~71 GiB allocatable) a 64Gi gufo would come back
Pending. The kernel args live in the schematic → Image Factory installer
image, not in the machine config (`topf apply --dry-run` only shows the
`systemReserved` diff), so the cap needs a rebuilt installer image plus a
c-02 reboot: `task talos:upgrade-node HOST=c-02`. c-02 is a Piraeus storage
node, so prepare the window with `docs/c02-shutdown.md`
(`--apply --no-shutdown` drains and runs `drbdadm down all` without power
off; `--restore` afterwards). LLM is down for the window: gufo is pinned to
c-02 and its model volumes are single-replica there. Do not reboot or drain
c-01/rpi-00 while c-02 is down (LINSTOR quorum).

Post-rollout checks:

- [ ] `/proc/cmdline` on c-02 shows `amdgpu.gttsize=57344
      ttm.pages_limit=14680064`
- [ ] `node_drm_memory_gtt_size_bytes{instance="192.168.68.254:9100"}` is
      60129542144 (56 GiB) and `C02DrmCollectorMissing` clears
- [ ] kubelet reports the reduced allocatable; gufo stays Running
- [ ] Watch GTT/TTM and the `C02*` alerts for 1–2 weeks before revisiting
      the cap or the reservation

Working plan: `.opencode/plans/c02-unified-memory.md` (local only —
`.opencode` is gitignored, so it is not in this repo).


# drbd volume check c-02
[2026-11-10T21:18:50Z] DRBD verify starting: node=c-02 peer=c-01 satellite=linstor-satellite.c-02-rzsqx
[2026-11-10T21:18:50Z] Resources to verify: 44
pvc-06af87a9-f49c-4699-bce1-ab4b97d7699c
pvc-0be0e149-8c24-41bb-9cd7-e2194217387f
pvc-13b662cd-f4a8-4e45-883f-790ae0bacc8b
pvc-13eb405b-ae52-49f2-974d-79f3c3d9e1a2
pvc-2177ae17-7492-4d5b-af7a-8bc929e1832f
pvc-2980fe5b-0512-401f-b475-fd3d3a77ffa9
pvc-2a0f9a6d-c101-405b-938e-f41015e8db15
pvc-3ccf9ad4-07b3-4472-b3db-cc4628b93300
pvc-3ec820ea-8b34-42d0-9e8a-344e90ed1b6c
pvc-4bb30f70-1d1f-4f3c-bf74-3ef233c9b10a
pvc-52ee0aee-2ad5-4a99-99fc-05686629cc82
pvc-5502b865-feae-434d-8a26-c0b9fc4e0556
pvc-5c5f4d81-cdfe-4e99-915b-d53c78d3a963
pvc-61e61c37-e760-412a-b6bf-8ce7f79ebd2b
pvc-65516952-90d0-4b43-bb52-b40d090499e7
pvc-66ca7fb9-1b01-47f5-bb27-d3bfea611cf3
pvc-6801d6f5-7d54-4cc4-b81e-656276a6cd09
pvc-6d2bdb60-0bd8-4177-85b4-ff5a28bf6539
pvc-73d4d761-0f70-43ae-adce-69801c8b32fa
pvc-73d61467-ea20-4676-87ba-de4a2e3f7922
pvc-766775f5-576a-4556-a209-0997d14b679c
pvc-84fecc17-75f5-42c9-aacc-67e2389e60b9
pvc-8585c129-7845-465c-9bcc-04b6187fe667
pvc-92194fd9-a826-4016-9ce5-93172c80f8b5
pvc-9716f790-7c42-4544-876a-61ed276abb6f
pvc-abd24bdf-4114-423e-b087-d02d4dee2d40
pvc-b0a075e6-2ab2-492c-b3bc-d5c2e6c8bda4
pvc-b1d56e2b-4c7e-41d3-bba9-52f010511316
pvc-bbbb39c6-f642-4915-88f3-e3c6638a9198
pvc-c22c27b4-bf8e-49c2-b1d5-c0a15f8e2e45
pvc-c98a5e7e-5259-4185-9931-7c4e206ed481
pvc-cd34c5f1-f813-48bc-aaeb-1bee2b785592
pvc-ce62374f-1cf5-42f1-b935-7778cd610a84
pvc-cee6c130-ebd2-46f8-bbee-ff8804f4baee
pvc-d292289c-0839-419b-bd66-92ae088eb42f
pvc-e7b7d2d6-67a5-4e71-8b5d-8bbea3b67e36
pvc-e8da8701-ca81-4216-a906-c2699034e4b2
pvc-ead28951-31cc-498c-8d63-769cc16e1c11
pvc-ec4ca458-e9c2-4a81-9c85-ceb6bc15e897
pvc-eed2bfce-fbd0-405a-9687-20f8db2b54cc
pvc-f653f466-d065-4891-9c97-97a0e4275dd7
pvc-f8466a74-1582-48ab-ba64-e9362c62202c
pvc-f8c0d241-96ed-477b-99bb-d9dd50daba35
pvc-ff3e2abd-6111-4cb8-9365-0cfc8f19a1a2
[2026-11-10T21:18:50Z] === verify pvc-06af87a9-f49c-4699-bce1-ab4b97d7699c ===
[2026-11-10T21:20:21Z] PASS: pvc-06af87a9-f49c-4699-bce1-ab4b97d7699c out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:20:51Z] === verify pvc-0be0e149-8c24-41bb-9cd7-e2194217387f ===
[2026-11-10T21:21:21Z] PASS: pvc-0be0e149-8c24-41bb-9cd7-e2194217387f out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:21:51Z] === verify pvc-13b662cd-f4a8-4e45-883f-790ae0bacc8b ===
[2026-11-10T21:22:22Z] PASS: pvc-13b662cd-f4a8-4e45-883f-790ae0bacc8b out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:22:52Z] === verify pvc-13eb405b-ae52-49f2-974d-79f3c3d9e1a2 ===
[2026-11-10T21:24:52Z] PASS: pvc-13eb405b-ae52-49f2-974d-79f3c3d9e1a2 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:25:22Z] === verify pvc-2177ae17-7492-4d5b-af7a-8bc929e1832f ===
[2026-11-10T21:25:53Z] PASS: pvc-2177ae17-7492-4d5b-af7a-8bc929e1832f out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:26:23Z] === verify pvc-2980fe5b-0512-401f-b475-fd3d3a77ffa9 ===
[2026-11-10T21:26:53Z] PASS: pvc-2980fe5b-0512-401f-b475-fd3d3a77ffa9 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:27:23Z] === verify pvc-2a0f9a6d-c101-405b-938e-f41015e8db15 ===
[2026-11-10T21:27:53Z] PASS: pvc-2a0f9a6d-c101-405b-938e-f41015e8db15 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:28:23Z] === verify pvc-3ccf9ad4-07b3-4472-b3db-cc4628b93300 ===
[2026-11-10T21:29:24Z] PASS: pvc-3ccf9ad4-07b3-4472-b3db-cc4628b93300 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:29:54Z] === verify pvc-3ec820ea-8b34-42d0-9e8a-344e90ed1b6c ===
[2026-11-10T21:30:24Z] PASS: pvc-3ec820ea-8b34-42d0-9e8a-344e90ed1b6c out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:30:54Z] === verify pvc-4bb30f70-1d1f-4f3c-bf74-3ef233c9b10a ===
[2026-11-10T21:31:25Z] PASS: pvc-4bb30f70-1d1f-4f3c-bf74-3ef233c9b10a out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:31:55Z] === verify pvc-52ee0aee-2ad5-4a99-99fc-05686629cc82 ===
[2026-11-10T21:32:25Z] PASS: pvc-52ee0aee-2ad5-4a99-99fc-05686629cc82 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:32:55Z] === verify pvc-5502b865-feae-434d-8a26-c0b9fc4e0556 ===
[2026-11-10T21:33:26Z] PASS: pvc-5502b865-feae-434d-8a26-c0b9fc4e0556 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:33:56Z] === verify pvc-5c5f4d81-cdfe-4e99-915b-d53c78d3a963 ===
[2026-11-10T21:34:26Z] PASS: pvc-5c5f4d81-cdfe-4e99-915b-d53c78d3a963 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:34:56Z] === verify pvc-61e61c37-e760-412a-b6bf-8ce7f79ebd2b ===
[2026-11-10T21:35:27Z] PASS: pvc-61e61c37-e760-412a-b6bf-8ce7f79ebd2b out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:35:57Z] === verify pvc-65516952-90d0-4b43-bb52-b40d090499e7 ===
[2026-11-10T21:36:27Z] PASS: pvc-65516952-90d0-4b43-bb52-b40d090499e7 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:36:57Z] === verify pvc-66ca7fb9-1b01-47f5-bb27-d3bfea611cf3 ===
[2026-11-10T21:37:27Z] PASS: pvc-66ca7fb9-1b01-47f5-bb27-d3bfea611cf3 out-of-sync=0 percent-in-sync=100.00
[2026-11-10T21:37:57Z] === verify pvc-6801d6f5-7d54-4cc4-b81e-656276a6cd09 ===
[2026-11-10T21:38:28Z] PASS: pvc-6801d6f5-7d54-4cc4-b81e-656276a6cd09 out-of-sync=0 percent-in-sync=100.00

# linstor-satellite.rpi-00 restart loop (fixed 2026-11-21)

`linstor-satellite.rpi-00` accumulated 95 container restarts between 2026-10-13 and
2026-11-07 02:57Z (stable since; exit code 143 = kubelet SIGTERM). Prometheus could not
show it (`retention: 14d`, the loop ended right at the retention edge); Loki's event stream
(`k8s_resource_type="events"`) did:

```
Unhealthy | Startup probe failed: dial tcp <pod-ip>:3366: connect: connection refused  (x268)
Killing   | Container linstor-satellite failed liveness probe, will be restarted
```

Cause: operator default probes (tcp :3366, `periodSeconds: 10`, `failureThreshold: 3`,
`timeoutSeconds: 1`) allow ~20s, but Java 25 needs ~25s to log
`NetComService started on port ...:3366` on this Pi (~81% CPU avg, load1 ~1.9). Kubelet
SIGTERM'd the container, backoff made the next start colder, loop sustained itself.

Fix: probe overrides in the rpi-00 `LinstorSatelliteConfiguration`
(`kubernetes/infra/piraeus-datastore/piraeus-datastore/_base/values.yaml`) - startup
5min (30x10s, 5s timeout), liveness 6x30s with 5s timeout. Memory limit untouched
(~260Mi of 512Mi in use).

- [ ] Decide whether to widen the same probes for c-01/c-02 via `talos-loader-override`
      (safe, but it rolls the storage satellites one at a time and severs DRBD connections -
      check `drbdsetup status` in a satellite pod afterwards)
- [ ] Verify after Flux reconciles: the pod must show the new probes and no new
      `Startup probe failed` events; restart counter must stay 0

Related noise, not the cause: rpi-00 logs `Could not determine block device information for
storage pool 'ssd-lvm-thin': Failed to create lvm volume` every ~3min. It is FullSync
applying c-01/c-02's pool definitions (c-01 logs the same for c-02's pools; LINSTOR only
knows `DfltDisklessStorPool` on rpi-00). Noise, but it keeps the Pi doing LVM work.

# Cilium TCPRoute is gated at operator startup (2026-12-13)

Forgejo's SSH `TCPRoute` attached to nothing despite a correct listener: `attachedRoutes=0`
on the `ssh` listener, empty route status, and no `:22` listener in the
`cilium-gateway-internal` CiliumEnvoyConfig. The operator logs only "Enqueued gateway for
Route ... route=forgejo" (the HTTPRoute) — never the TCPRoute.

Cause: the operator feature-detects the optional Gateway API CRDs (`tcproutes` at
`gateway.networking.k8s.io/v1`) once at startup. Until the `gateway-api-crds` bundle bump to
1.6.2 the cluster served TCPRoute only as `v1alpha2` (it went GA/`v1` in Gateway API 1.6.0),
so the then-running operator had TCPRoute support disabled. Bumping the CRD alone does not
re-run detection.

Fix: restart the operator after the CRD bump, then check `attachedRoutes=1` on the `ssh`
listener and a `portValue: 22` listener in the CiliumEnvoyConfig above. Keep the
`renovate.json` ceiling until Cilium knows a newer bundle.

## Envoy Gateway migration (2026-12-29)

Cilium's default Envoy `grpc_web` filter (cilium#31933, fixed in #45984)
breaks kagent's gRPC-Web API through the gateway. Envoy Gateway only
injects `grpc_web` for listeners serving a GRPCRoute, and this cluster
has none, so migrating fixes kagent by construction.

Commit order: pre-deploy Envoy Gateway v1.10.1 alongside Cilium
(`c6ef9338`; CRDs from raw chart sources via a wait-gated Orphan
Kustomization — the chart's `crds.enabled` stays false because wiremind
owns the Gateway API CRDs), ClientTrafficPolicy for real client IPs
(`b4e42444`), GitRepository ignore string fix (`04c9552e`),
source-controller 512Mi (`51732395`), remove Cilium gateways
(`2b4fbe51`), activate Envoy Gateway as internal/external (`dca32aab`),
netpol fixes for the Envoy Gateway proxies (`1d050858`, `a21c1c52`),
trusted-proxy follow-ups for real visitor IPs (`7f405f37` ntfy,
`7ee82bc8` forgejo — the first forgejo attempt `94190657` put the key in
`[server]`, but Forgejo reads `REVERSE_PROXY_*` from `[security]`).

Post-cutover checklist:
- [x] Gateways `internal`/`external` Programmed on 192.168.69.7/.8 (lbipam pins)
- [x] All HTTPRoutes/TCPRoute reattached (ntfy, forgejo web+SSH, immich, zigbee2mqtt, llm, portfolio, home-assistant, phela, kagent)
- [x] DNS records restored (external-dns policy: sync) and the public site reachable through the tunnel
- [x] kagent UI loads and its gRPC-Web API works (the original goal)
- [x] git over SSH works (EG TCP listener port shifting)
- [x] ClientTrafficPolicy trusts pod-originated XFF (10.42.0.0/16: cloudflared, netbird)
- [x] ntfy behind-proxy: true — visitor identity/rate limiting now XFF-based (ntfy has no INFO access logs)
- [x] Real visitor IP behind Envoy: ntfy `NTFY_PROXY_TRUSTED_HOSTS=10.42.0.0/16` strips the Envoy-appended cloudflared pod hop (3 distinct XFF probes -> `visitors` 0->3); forgejo `REVERSE_PROXY_TRUSTED_PROXIES=10.42.0.0/16` under `[security]` (Forgejo reads it there, not `[server]`; limit stays 1) — probes now log the client IP, not the Envoy pod. Both trust the whole pod CIDR; full cluster netpols to follow.
- [x] Cleanup commit: cilium `gatewayAPI.enabled: false`, PodMonitor for envoy, legacy `fromEntities: ingress` dropped (KRR right-sizing deferred)

Rollback: `git revert` the activation + removal commits restores the Cilium gateways.

## Gateway API CRDs: wiremind -> official kubernetes-sigs (2026-12-30)

With Cilium's Gateway API controller off, Envoy Gateway is the sole
consumer, so the third-party wiremind chart that delivered the
`gateway.networking.k8s.io` CRDs lost its reason to exist (old TODO).
Replaced by a GitRepository (`kubernetes-sigs/gateway-api` v1.6.2) +
wait-gated Orphan Kustomization applying `config/crd/experimental` — the
same channel/content wiremind shipped (standard + x-k8s.io + the
safe-upgrades VAP), mirroring the `envoy-gateway-crds` pattern. EG 1.10
is compiled against Gateway API 1.6.1 (compatibility matrix); cluster
k8s 1.37.4 is inside the tested 1.34-1.37 range.

Two commits: `dd0412a0` applied the official CRDs alongside wiremind
(phase 1 verified a no-op: CRD UIDs/timestamps unchanged, keep
annotations on all 13 CRDs + VAP + Binding), then the wiremind chart +
HelmRelease were deleted. The Renovate ceiling `<1.7.0` stays, re-based
from Cilium to the EG compatibility matrix.

Incident — the handover was not zero-downtime. `helm uninstall` reads
`helm.sh/resource-policy` from the release's stored manifest, not the
live objects (helm/helm#8132, #10890; fixed for Helm 4.4.0 in #32769,
no v3 backport), so the post-install keep annotations were ignored:
the ~14:36Z uninstall deleted all 13 CRDs + VAP + Binding, cascading
into every Gateway/Route CR and the Envoy data plane — full outage
until the apply Kustomization recreated the CRDs at ~14:46Z and the
trees re-converged (~15:05Z). Lesson: a live-object keep cannot
protect a Helm uninstall; the annotation must sit in the chart's
manifest before the release goes away (impossible here — wiremind's
chart is read-only), or the release storage must be removed first.
End state is safe: the CRDs are KS-owned now (prune:false + Orphan),
immune to both Helm uninstalls and KS pruning.

Post-migration checklist:
- [x] wiremind HelmRelease/OCIRepository gone; no `sh.helm.release.v1.gateway-api-crds.*` secrets in kube-system
- [x] CRDs recreated by the apply KS from the official source (v1.6.2, experimental channel)
- [x] Gateways internal/external Programmed; Envoy data plane back (fresh pods, 0 restarts)
- [x] KS-managed + Flagger routes serving (ntfy, forgejo, portfolio/jan-site, kagent-ui, grafana, immich — all 200)
- [x] scroop prowlarr/radarr/sonarr routes restored via forced re-apply (`flux reconcile hr --force`): Helm does not re-apply resources deleted outside an upgrade — 26/26 HTTPRoutes back, sonarr probe 302
- [ ] portfolio Flagger canary `Failed` (outage side effect; jan-site stable serving 100%) — needs retry or rollback
