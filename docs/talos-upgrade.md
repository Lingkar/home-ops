# Talos and Kubernetes upgrades

Runbook for bumping `talosVersion` and `kubernetesVersion` in
`talos/topf.yaml` (Renovate commits these; the repo is the source of truth).

## Order: control plane first, then workers, then `upgrade-k8s`

1. **`c-01` (control plane) first.**
   `topf apply` renders the new `kubernetesVersion` into every node's
   config: the control-plane static pod images on c-01 and the kubelet
   image (`KubeletConfig`) on all nodes. Upgrading a worker first puts a
   newer kubelet in front of an older kube-apiserver, which violates the
   Kubernetes version skew policy (kubelet must not be newer than the API
   server). Upgrade the control plane node first so the API server reaches
   the new version before any worker kubelet does.
2. **Workers after the control plane is back and healthy**, one node at a
   time: `c-02`, then `rpi-00` (or either worker order; never two storage
   nodes at once).
3. **`task talos:upgrade-k8s` last**, after all nodes run the new Talos
   version. It converges kubelet/kube-proxy/manifests; with the topf-rendered
   config already carrying the new images it is mostly an idempotent check.

Do not upgrade workers before the control plane. (An earlier upgrade did
rpi-00 first and left kubelet 1.37.4 talking to apiserver 1.37.2 until c-01
was done.)

## Pre-flight

- `task talos:apply-dry-run` must exit cleanly (not just show exit status 2)
  with the expected diff on all three nodes. Fix config validation errors
  first — e.g. Talos rejects a node that sets kubelet options in both
  `.machine.kubelet` and a `KubeletConfig` document with
  `kubelet config is already set in v1alpha1 config (.machine.kubelet)`.
  Put kubelet options in the `KubeletConfig` document only.
- DRBD: all resources `UpToDate`, no `Outdated`/`Unknown`/`Connecting`,
  `out-of-sync: 0` (`drbdsetup status` inside a satellite pod).
- `linstor node list`: all three satellites `Online`; `linstor-csi-node`
  pods healthy (not stuck in Init).
- Velero: recent daily backup (`velero-pv-snapshots-remote-daily`).
- **New schematic → submit to the Image Factory first.** If a node's
  `talos/schematics/<host>.yaml` changed, topf computes a new schematic ID
  locally but the installer image does not exist until the schematic is
  registered: `cd talos && topf --submit-to-factory schematic-ids`.
  Otherwise the upgrade fails with
  `failed to resolve reference "...:<version>": not found`. Compare
  `topf schematic-ids` with the `schematic_actual` topf reports when the
  upgrade starts.
- From non-interactive shells set `TOPF_CONFIRM=false` for `topf apply` and
  `topf upgrade` (otherwise confirmations are auto-declined and the command
  skips).

## Per-node procedure (one node at a time)

1. Cordon and drain:
   - `kubectl cordon <node>`
   - `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data --timeout=180s`
   - **Single-instance CNPG pods block the drain** (their PDB allows 0
     disruptions): delete the pod directly (`kubectl -n <ns> delete pod
     <cluster>-1`) so the CNPG operator recreates it elsewhere. Make sure
     the CNPG operator pod itself is running (not Pending). The same
     bypass-PDB pattern is in `scripts/c02-shutdown.sh --force-drain`.
2. Storage nodes only (`c-01`, `c-02`): in the node's `linstor-satellite`
   pod run `drbdadm down all`, then confirm `drbdsetup status` says
   `# No currently configured DRBD found`.
   - If it fails with `State change was refused by peer node`, a diskless
     primary elsewhere still has a volume open — usually a pod that was
     evicted and rescheduled onto the other node but still uses a
     single-replica volume that lives on this node. Delete that pod and
     retry. On `c-01` the single-replica volume is `immich-library`
     (`pvc-21d1979c…`, ZFS `hdd-raidz-thin` exists only on c-01); its pod
     (`immich-server`) is the usual culprit.
3. `TOPF_CONFIRM=false task talos:apply-node HOST=<node>`
4. `TOPF_CONFIRM=false task talos:upgrade-node HOST=<node>`
   (installs the installer image, reboots, waits for Ready and uncordons).
   `c-01` is the only control plane: the API/etcd are unavailable for the
   duration of its reboot — unavoidable, do it alone.
5. Verify before the next node:
   - `talosctl --nodes <ip> get version` → new Talos version
   - `kubectl get node <node>` → Ready + new kubelet version
   - satellite pod Running, LINSTOR node Online with its new pod IP
     (takes ~30–60 s after reboot), CSI node registered
   - DRBD `UpToDate`, `out-of-sync: 0`
   - `kubectl get pods -A | grep -vE "Running|Completed"` clean
6. If a CNPG operator pod went Pending during the drain (single control
   plane down + c-02 at maxPods), the DB pods stay gone until the operator
   is scheduled again — usually fixed by c-01 returning/uncordoning.

## Known post-upgrade pitfalls

- **Nodes at ~99 % memory requests / Pending DaemonSet pods.** Nodes are
  sized close to 100 % requests (KRR right-sizing), and the 52 Gi
  `systemReserved` on c-02 leaves less slack. After drain+reboot churn the
  scheduler can refill a node's requests, leaving no room for recreated
  DaemonSet pods (`falco`, `velero/node-agent`,
  `opentelemetry-kube-stack-daemon-collector`). Move one movable
  Deployment pod off the node so the pinned DaemonSet pod takes the slot:
  delete a running pod whose replacement can only fit on another node
  (e.g. `phela` from rpi-00 → c-02, `linstor-controller` 4 Gi from c-01 →
  c-02). Pods with a required `kubernetes.io/hostname` nodeAffinity
  (`scroop/nfs-media*` pinned to c-01) just come back to the same node —
  don't pick those, and DaemonSet/static pods are pinned by definition.
  Wait for the freed slot to be taken by the Pending pod before checking
  the replacement's node.
- **Pods on `rpi-00` that only run on amd64.** `scroop` workloads have no
  arch selector; a drain can place one on rpi-00 (`exec format error`).
  Delete it and it reschedules to an amd64 node.
- Draining `c-01`/`c-02` takes the whole node's pods with it; c-02's
  workloads mostly cannot fit on c-01/rpi-00 (123 GiB vs 15 GiB + 3 GiB),
  so many pods stay Pending until c-02 returns. Keep the c-02 window short.
- Harbor/other Helm releases mid-rollout can be stuck on an RWO volume
  attach across nodes; they reconcile once both nodes are back.

## Closing checks

- `task talos:apply-dry-run` → `no changes to apply` on all three nodes.
- `task talos:upgrade-k8s` completes; `task talos:apply-dry-run` still clean
  afterwards.
- `kubectl get nodes -o wide` shows the new kubelet version on all nodes;
  `kubectl get --raw /version` shows the new `gitVersion`.
- DRBD checklist from `docs/linstor-recovery.md` §5; all CNPG `Cluster`s
  `Cluster in healthy state`; no non-Running/Completed pods.
- c-02 specific: `maxPods: 200` and `systemReserved.memory: 52Gi` in the
  kubelet config, GTT/TTM kernel args (`amdgpu.gttsize=57344`,
  `ttm.pages_limit=14680064`) in `/proc/cmdline` (see `logs.md`, c-02
  unified memory).
