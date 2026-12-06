# LINSTOR runtime recovery (satellite offline, quorum loss, stuck volumes)

Practical runbook for the failure modes hit on 2026-10-19 when the `c-01`
satellite went `OFFLINE` and never reconnected. Covers:

1. satellite pod `Running` but LINSTOR node `OFFLINE` / controller holds a stale connection
2. `VolumeWithoutQuorum` force-demotion + disks stuck `Outdated`
3. `drbdadm down all` blocked by a stale kubelet mount
4. kernel-wedged DRBD / stuck `drbdsetup suspend-io` (§6, §8)
5. verification checklist (§5)

See also:
- `docs/linstor-suspend-io-deadlock.md` - deep-dive on §8: evidence, root-cause
  analysis, recurrence checklist, and upstream issue template
- `docs/linstor-drbd-upstream-issues.md` - mapping of local DRBD symptoms to
  `LINBIT/drbd` issues, and what to file or comment on
- `docs/linstor-orphan-cleanup.md` - deleting orphaned resource definitions / kernel leftovers
- `docs/linstor-snapshot-gc.md` - snapshot garbage collection
- `docs/control-plane-shutdown.md` - `drbdadm down` before shutdown

## Helpers

```sh
LS() { kubectl -n piraeus-datastore exec deploy/linstor-controller -- linstor --no-pager "$@"; }

# Run a command inside the satellite container for a node (pod names have random suffixes).
sat() {
  node=$1; shift
  pod=$(kubectl -n piraeus-datastore get pods -l app.kubernetes.io/component=linstor-satellite \
    -o wide --no-headers | awk -v n="$node" '$7==n{print $1}')
  kubectl -n piraeus-datastore exec "$pod" -c linstor-satellite -- "$@"
}
```

Nodes: `c-01` (control-plane + storage), `c-02` (storage), `rpi-00` (no storage
pool, only diskless tiebreaker replicas). Each node has its own operator-managed
satellite DaemonSet (`linstor-satellite.<node>`).

## 1. Satellite `Running` but node `OFFLINE`

Symptoms:

- `LS node list` shows `OFFLINE` and an **empty `Platform`** column (healthy
  nodes show `LINUX`).
- `linstor-csi-node-*` on that node is stuck `Init:0/1` (init container
  `linstor-wait-until satellite-online <node>` never exits).
- LINSTOR resources on that node show `Unknown`.
- The satellite pod is `2/2 Running` and listening on `3366`, but the controller
  has no live connection.

Diagnose:

```sh
LS node list

# controller's satellite sockets (look for the node's current pod IP)
kubectl -n piraeus-datastore exec deploy/linstor-controller -- \
  sh -c 'ss -tnp | grep -E ":3366"'

# controller view: stale CLOSE-WAIT/LAST-ACK to an OLD pod IP while the
# satellite pod now has a new IP means the controller never re-handshaked
kubectl -n piraeus-datastore logs deploy/linstor-controller --tail=300 | \
  grep -iE "Establishing connection|authenticated|ONLINE|OFFLINE|PeerClosing"
```

Fix (low risk, no data path change):

```sh
LS node reconnect c-01
```

Healthy reconnect log sequence:

```text
Establishing connection to node 'c-01' ...
Sending authentication to satellite 'c-01'
Changing connection state of node 'c-01' from OFFLINE -> CONNECTED
Satellite 'c-01' authenticated
Sending full sync to Node: 'c-01'
Changing connection state of node 'c-01' from CONNECTED -> ONLINE
```

If it does not reconnect, restart the controller (single replica; DRBD data path
keeps running, only the LINSTOR control API blips):

```sh
kubectl -n piraeus-datastore rollout restart deploy/linstor-controller
```

Note: `reconnect` triggers a **full sync** of every resource to the satellite.
Expect the satellite to churn `DeviceManager cycle N` and briefly spike CPU.
Do not reconnect while another node is already down (see section 2).

## 2. Quorum loss -> `VolumeWithoutQuorum` force-demotion

Most 3-replica resources use `DrbdOptions/Resource/quorum: majority` (2 of 3).
Replicas are usually 2 diskful (`c-01`, `c-02`) + 1 diskless tiebreaker
(`rpi-00`). If **two** nodes are unavailable at the same time - even for a few
seconds during a reconnect - quorum is lost and the `linstor-affinity-controller`
forces the volume down:

```text
Warning VolumeWithoutQuorum pod/garage-0: Pod was evicted because attached volume lost quorum
Warning VolumeWithoutQuorum pvc/...: Volume is forcefully demoted as there are Pods stuck terminating
```

Result: both diskful replicas can end up `Outdated`; the pod is evicted and
cannot remount (`NodePublishVolume failed ... failed to set source device
readwrite`).

Rules to avoid it:

- Make sure **all other nodes are `Online`** before `node reconnect` / controller
  restart. Watch `rpi-00`: it was the node that blipped and dropped quorum.
- Reconnect one node at a time and re-check `LS node list` between nodes.
- Do not reboot/drain two storage nodes together.
- Satellite **pod** restarts are not harmless either: DRBD connections live in
  the satellite pod's network namespace and are addressed by pod IP, so every
  resource reconnects and short write gaps can leave KiB-scale divergence
  (§3.4). Restart one storage satellite at a time.

## 3. All diskful replicas `Outdated` (no UpToDate source)

Symptoms:

```sh
LS resource list -r <pvc-...>      # Outdated on all diskful replicas
sat c-02 drbdadm status <pvc-...>  # disk:Outdated, peer-disk:Outdated, WFBitMapS
```

This is a DRBD split-brain/generation mismatch. LINSTOR will not pick a source
automatically; you must choose the replica that has the newest data (typically
the node that was serving the pod, and/or was taking snapshots last).

### 3.1 Find the backing LVM thin volume (on the source node)

```sh
sat c-02 sh -c 'lvs -o lv_name,vg_name,lv_size,lv_attr,pool_lv --noheadings | grep <res-uuid>'
# e.g. pvc-<uuid>_00000  vg1  <20.01g  Vwi-aotz--  thin
```

### 3.2 Take a safety snapshot (thin LVs only)

```sh
sat c-02 lvcreate -s -n <lv>_presplit vg1/<lv>
sat c-02 sh -c 'lvs -o lv_name,lv_attr,pool_lv --noheadings | grep presplit'
```

Existing LINSTOR/Velero snapshots (`..._snapshot-<uuid>`) can also be used as a
fallback. Check `LS snapshot list` and `velero backup get`.

### 3.3 Promote the source and resolve the mismatch

```sh
# On the node that has the newest data (here c-02):
sat c-02 drbdadm primary --force <pvc-...>

# Check both sides:
sat c-02 drbdadm status <pvc-...>
sat c-01 drbdadm status <pvc-...>
```

In the 2026-10-19 recovery, `primary --force` alone made **both** disks
`UpToDate`/`Consistent` and no data had to be discarded.

If `WFBitMapS` persists and the out-of-sync backlog keeps growing while the
resource is `Primary`, the bitmap sync is stuck (LINSTOR may still report
`UpToDate`). Kick it from the **Secondary**:

```sh
sat c-01 drbdadm disconnect <pvc-...>
sat c-01 drbdadm connect <pvc-...>
sat c-02 drbdadm status <pvc-...>   # expect peer-disk:UpToDate, no replication: line
```

The Grafana "out-of-sync" panel is `drbd_peerdevice_outofsync_bytes > 0`. A
**constant** non-zero value while `replication:Established` and
`peer-disk:UpToDate` (e.g. 48 KiB on the Garage meta volume) may be a stale
bitmap residual - **but it can also be real divergence** (see §3.4). Confirm
with an online verify before ignoring it.

Only if the other side stays divergent (`Outdated`/`Inconsistent`) and will not
resync, discard the **loser's** data - never the source:

```sh
# DESTRUCTIVE: discards that node's local copy, then resyncs from the source.
sat c-01 drbdadm disconnect <pvc-...>
sat c-01 drbdadm connect --discard-my-data <pvc-...>
```

### 3.4 Small `out-of-sync` with both replicas `UpToDate`: verify before ignoring

A non-zero `drbd_peerdevice_outofsync_bytes` can persist while LINSTOR and
`drbdadm status` show both diskful replicas `UpToDate` and the connection
`Established`. **Do not assume this is a stale bitmap.** On 2026-11-10 a
constant 12 KiB on `netbird-var` proved to be 3 genuinely different 4 KiB
blocks.

The metric mirrors the kernel counter (`drbd-reactor` relays
`drbdsetup events2`); `drbdsetup status --json` reports it in **KiB** under
`.connections[].peer_devices[].out-of-sync`. It is not a Prometheus artifact,
so restarting the exporter cannot change it. LINSTOR resources have no
`/etc/drbd.d` config, so `drbdadm` prints
`Don't know which config file belongs to resource ...`; it still works for
status/verify, but `drbdsetup` is the unambiguous tool. Node ids are cluster
wide (currently `c-01=1`, `c-02=0`, `rpi-00=2`); the minor
(`.devices[0].minor`) is per node and may change after reconnects - fetch it
fresh.

1. Kernel truth:
   ```sh
   sat c-02 drbdsetup status <pvc-...> --json |
     jq '.[0] | {disk: .devices[0]["disk-state"], minor: .devices[0].minor,
                peers: [.connections[] | {name, pd: .peer_devices}]}'
   ```
2. Verify (online; run it on the replica under suspicion, preferably the
   unmounted secondary, naming the authoritative node's peer id and volume):
   ```sh
   sat c-02 drbdsetup verify <pvc-...> 1 0    # peer 1 = c-01, volume 0
   sat c-02 sh -c 'dmesg | grep <pvc-...> | grep -i verify | tail -3'
   ```
   Look for `Starting Online Verify from sector 0` followed by either
   `Online verify done (...)`, or `Online verify found N 4k blocks out of
   sync!`. **Verify only detects/marks mismatches - it does not resync them.**
   A run that reports no mismatch is a true PASS; one that reports blocks
   needs the repair below.
3. Repair by resyncing the **stale** copy from the data-serving node (never
   the reverse). On the secondary's satellite, using its current minor:
   ```sh
   sat c-02 drbdsetup invalidate <minor> --sync-from-peer-node-id=1
   ```
   Expect `disk(... -> Outdated) [invalidate]` and `SyncTarget`, then a
   **full-device** resync (`Began resync as SyncTarget (will sync ... KB)`) and
   `disk(Inconsistent -> UpToDate)`. 256 MiB took 6 s; 10 GiB ~80 s at
   ~130 MB/s. The invalidated volume must not be mounted.
4. Confirm parity and resolution: `out-of-sync = 0`,
   `replication-state: Established`, `peer-disk-state: UpToDate`; re-run the
   verify (no "found ... out of sync" line); `LS resource list` shows
   `UpToDate`; the alert resolves once the metric is 0.

Case study 2026-11-10: `netbird-var` (256 Mi, Primary on c-01) reported a
constant 12 KiB with both disks `UpToDate`; verify found exactly 3 mismatched
blocks; `invalidate` + full resync from c-01 finished in 6 s and a re-verify
was clean.

`scripts/drbd-verify-c02.sh` runs verify over every c-02 resource sequentially
(logs under `tmp/`, no automatic resync). It reports PASS based on the kernel
counters, so confirm a run really started via the `Starting Online Verify`
dmesg line when in doubt.

Do **not** use `drbdadm connect --discard-my-data` for this; `invalidate` is
the direct, direction-safe tool for a small known divergence.

### 3.5 Verify and clean up

```sh
LS resource list -r <pvc-...>      # expect UpToDate on the source, InUse when pod mounts
kubectl -n <ns> get pods           # app pod should mount and start
# once satisfied, remove the temporary snapshot:
sat c-02 lvremove vg1/<lv>_presplit
```

## 4. `drbdadm down all` fails: "Device is held open by someone"

Example:

```text
pvc-...: State change failed: (-12) Device is held open by someone
/dev/drbdNNNN open_cnt:1, writable:1
opened by init ... / opened by mount ...
```

Cause: a pod was evicted (drain) but its kubelet bind mount under
`/var/lib/kubelet/pods/<pod-uid>/volumes/kubernetes.io~csi/<pv>/mount` was never
unmounted, because the CSI node plugin on that node was stuck (`satellite-online`
init) and could not run `NodeUnpublish`/`NodeUnstage`.

Diagnose from the host:

```sh
talosctl --nodes <node-ip> read /proc/mounts | grep drbd
# shows: /dev/drbdNNNN /var/lib/kubelet/pods/<uid>/volumes/kubernetes.io~csi/<pv>/mount ...
```

Why you cannot just `umount` from the satellite pod:

- The satellite pod is privileged but has **no host mount/PID namespace**
  (`hostPID=false`, only `hostIPC=true`), so the host mount is invisible to it.
- Talos' host root has **no `umount`, `nsenter`, `sh`, or `cat`**. From a
  `hostPID` helper, `nsenter -t 1 -m` resets root to the Talos root, so there is
  no userspace binary to execute.

Options:

1. **Reboot the node** - the kernel tears the mount down on shutdown. Safe for a
   single-replica volume (no peers to resync); expect a possible `fsck` on next
   mount if the journal was aborted.
2. If the volume is single-replica and the node is going down anyway, skipping
   `drbdadm down` for it is acceptable - the backing zvol/LV keeps the data.
3. Do not use `drbdsetup down --force` while it is still mounted; it can corrupt
   the filesystem.

Prevention: make sure `linstor-csi-node` is healthy (not stuck in `Init`) before
draining a node, so mounts are released cleanly.

## 5. Verification checklist

```sh
LS node list                  # all 3 Online, Platform=LINUX
LS resource list              # expect only UpToDate / Diskless, no Outdated/Unknown/Connecting
sat c-01 drbdsetup status all --json \
  | jq -r '.[] | .name as $n | [ .connections[]? | .peer_devices[]? | (.["out-of-sync"] // 0) ] | select(max > 0) | "\($n) max-oos=\(max) KiB"'   # should be empty
kubectl -n piraeus-datastore get pods | grep -E 'satellite|csi-node'
kubectl get pods -A | grep -vE 'Running|Completed'   # only known-unrelated failures
kubectl get nodes              # all Ready, not SchedulingDisabled
kubectl get events -A | grep -i VolumeWithoutQuorum  # should be old only
```

A healthy cluster shows, per resource, `c-01` and `c-02` `UpToDate` and
`rpi-00` `Diskless` (unless a volume is single-replica on a specific pool).

## 6. Kernel-wedged DRBD - forced reboot / physical power cycle

This is the escalation when the DRBD kernel state itself is stuck. A satellite
restart or `drbdadm` will not help; the tasks are in uninterruptible `D` state.

Symptoms:

- `drbdadm status` shows resources `suspended:quorum` / `blocked:upper`.
- `drbdadm down <res>` and `conn`/`disconnect` **hang**; connections are stuck in
  `Disconnecting`.
- `drbdsetup del-peer` / `forget-peer` / `suspend-io` processes are stuck in
  `D` state (some may be days old).
- LVM operations (`lvcreate -s`, `lvs`) hang on the thin-pool lock.
- Postgres (or other) processes are in `D` state (blocked I/O), and pods can be
  stuck `Terminating` with `KillPodSandbox ... DeadlineExceeded`.
- The node may still answer ping and even expose kubelet (`:10250`) and
  node-exporter (`:9100`), while the **Talos API (`:50000`) is refused**.

Confirm whether the node actually rebooted:

```sh
# node-exporter may still be reachable even when apid is not
curl -s http://<node-ip>:9100/metrics | grep node_boot_time_seconds
talosctl --nodes <node-ip> read /proc/uptime   # fails while apid is down
kubectl get node <node> -o jsonpath='{.status.nodeInfo.bootID}{"\n"}'
talosctl --nodes <node-ip> service kubelet
```

If the boot time is old, the node did not reboot. It is hung in the kernel
restart path (`kernel_restart` -> `device_shutdown`), and a **physical power
cycle** is required.

### Pre-reboot checklist

1. **Move the LINSTOR control plane off the node** so it stays available:
   ```sh
   kubectl -n piraeus-datastore delete pod \
     -l app.kubernetes.io/component=linstor-controller \
     -l app.kubernetes.io/component=linstor-csi-controller \
     -l app.kubernetes.io/component=linstor-affinity-controller
   ```
   (or delete the specific pods). Cordon the target node first so the new pods
   schedule on the healthy node. The controller/csi-controller are Deployments
   with no PVC, so this is safe.
2. **Cordon** the target node.
3. **Protect volumes whose only UpToDate replica is on the node** (e.g. a
   single-replica PVC on that node). Take an LVM thin snapshot if LVM responds:
   ```sh
   lvcreate -s -n <lv>_prereboot vg1/<lv>
   ```
   If `lvcreate` hangs, skip it - the LV data persists across a reboot; ext4
   journal replay / fsck may be needed.
4. Do **not** run `drbdadm down all` - it will hang on the same resources.

### Reboot

```sh
talosctl --nodes <node-ip> reboot --mode force --wait=false
```

Talos `--mode force` skips `StopAllPods` and the pre-shutdown/unmount phases
(which is what hangs). Note it still calls the kernel restart, which can hang in
`device_shutdown` on the wedged DRBD/LVM devices. If the node stays pingable
with `:50000` refused and the boot time unchanged, **power-cycle it physically**.
After power-on, wait for `:50000`/kubelet and confirm a new `bootID`/`uptime`.

### Post-reboot

- LINSTOR re-creates resources on the returning node; watch the state counts
  until there is no `Unknown`/`DELETING`:
  ```sh
  LS resource list | ...   # expect only UpToDate / Diskless, maybe a temporary SyncTarget
  ```
  Volumes whose other replica was behind resync automatically (e.g. Garage's
  c-01 replica from c-02). Do not uncordon until resources are healthy.
- Uncordon the node, then verify workloads. App pods may crash-loop until their
  dependencies are up (e.g. Immich until its CNPG DB is ready).
- Check the thin pool and snapshots: `lvs -o lv_name,data_percent,metadata_percent vg1/thin`.
- Remove the `_prereboot` snapshot after validating the volume.

### Lessons / prevention

- **Never reconnect or reboot a node while another node is already offline.**
  Most resources use `DrbdOptions/Resource/quorum: majority`; two unavailable
  nodes drop quorum, force-demote the volume, and the affinity controller evicts
  pods (`VolumeWithoutQuorum`).
- **Large data-mover backups can wedge the node.** With
  `snapshotMoveData: true`, Velero/Kopia reads the whole PVC and uploads it. A
  100 Gi PVC (Immich library) turned a ~10 min backup into ~2 h, saturated the
  network, caused DRBD `PingAck did not arrive in time` / `NetworkFailure`, and
  left stuck `drbdsetup`/LVM operations and leaked data-mover temp PVs.
  Exclude large PVCs from Velero (`velero.io/exclude-from-backup: "true"` on the
  PVC) or back them up via a separate, throttled path.
- **Check for leaked data-mover temp volumes** after failed backups:
  ```sh
  kubectl get pv | awk '$5=="Released"'
  LS resource list | grep DELETING
  ```
- The Grafana "out-of-sync" panel uses `drbd_peerdevice_outofsync_bytes`; a
  constant non-zero value with `replication:Established` / `peer-disk:UpToDate`
  can be a stale bitmap residual **or real divergence** - verify it (§3.4)
  instead of assuming it is harmless. Satellite pod restarts alone can produce
  such divergence (the pod-IP change severs the DRBD connections).

### Case study - 2026-10-21 (Immich backup -> wedged c-02)

- 02:15-04:16 UTC remote daily backup uploaded the 100 Gi Immich library
  (`snapshotMoveData: true`). DRBD `NetworkFailure` appeared on c-01/c-02 at
  03:22.
- From then on the 4-hourly local CSI backups failed 33/72 volumes with
  `DeadlineExceeded`; 5 resources were stuck `DELETING` and 6 data-mover temp
  PVs (`Released`, including a 100 Gi one) leaked.
- `linstor node reconnect`/targeted `drbdadm` could not clear it: `drbdsetup`
  processes were stuck in `D` state since 03:22 and a `suspend-io 1018` from
  04:00 blocked I/O (postgres in `D` state).
- Controllers were moved to c-01, c-02 cordoned, a `_prereboot` LVM snapshot of
  Garage taken, then `reboot --mode force`. The kernel restart hung in
  `device_shutdown`; a **physical power cycle** was required.
- After boot: all satellites Online, resources reconciled to 94 `UpToDate` /
  46 `Diskless`, Garage's c-01 replica resynced from c-02, and the leaked
  `DELETING` resources/PVs were cleared by the reboot.
- Mitigation applied: `immich-library` PVC got
  `velero.io/exclude-from-backup: "true"` (see `docs/immich-rollout.md`).

## 7. Stale diskless tiebreaker UUID (one resource stuck `Connecting`)

After a reboot/resync, a diskless tiebreaker (usually `rpi-00`) can keep the old
DRBD UUID while the diskful pair has a new current UUID. LINSTOR shows the
resource as `UpToDate`/`Diskless`, but the connection column is
`Connecting(...)` on the tiebreaker, and the kernel log on that node says:

```text
Current UUID of peer does not match my exposed UUID.
...: Declined by peer rpi-00 (id: 2), see the kernel log there
```

Fix (safe - the diskless node has no data):

```sh
sat rpi-00 drbdadm disconnect <pvc-...>
sat rpi-00 drbdadm down <pvc-...>
sat rpi-00 drbdadm up <pvc-...>       # LINSTOR may not auto-recreate after a manual down
sat rpi-00 drbdadm status <pvc-...>   # expect both peers Connected / peer-disk UpToDate
```

`connect --discard-my-data` alone may not clear it: the stale UUID lives in the
in-memory diskless resource, and only `down`/`up` recreates it with the current
UUID. Only do this on `rpi-00` (or another diskless replica) - never on a
diskful replica without checking the data/peers.

## 8. Stuck `drbdsetup suspend-io` -> satellite `OFFLINE` + quorum-taint flapping

This is the kernel-wedged variant where one DRBD resource deadlocks against its
mounted filesystem during a snapshot/`suspend-io`. Unlike §6 it can hide for
days: the node answers ping/kubelet and the satellite pod stays `Running`, but
the first controller (re)connect after a restart cannot authenticate it.

Full evidence, root-cause analysis, a recurrence checklist, and a ready-to-fill
upstream report are in `docs/linstor-suspend-io-deadlock.md`.

Symptoms:

- `LS node list` shows the node `OFFLINE` with an **empty `Platform`** while the
  satellite pod is `2/2 Running`.
- Controller log repeats `ACR: No active connection to satellite '<node>'`
  every 10s, but `ss -tnp` in the controller shows an `ESTAB` socket to the
  satellite pod IP on `:3366`.
- Satellite log stops after the `Checking support for ...` lines; there is no
  `Satellite '<node>' authenticated`.
- `drbdadm status` on that node fails fast with:
  ```text
  Command 'drbdsetup status' did not terminate within 5 seconds
  ```
- On the host (privileged pod with `hostPID`), several processes are in `D`:
  ```text
  drbdsetup super_lock                 # e.g. `drbdsetup suspend-io 1017`
  jbd2/drbd1017-8 __drbd_make_request
  lvm __drbd_make_request
  drbd_r_pvc-<uuid> drbd_suspend_io
  ```
  `/proc/<pid>/stack` for `drbdsetup`:
  ```text
  super_lock
  bdev_super_lock
  fs_bdev_freeze
  bdev_freeze
  drbd_nl_suspend_io_doit [drbd]
  ```
- The affected resource is suspended `disk:Outdated quorum:no blocked:upper`
  on the peer(s), and typically `Connecting(<offline-node>)`.
- `linstor.linbit.com/HighAvailabilityController` taints nodes with
  `drbd.linbit.com/lost-quorum:NoSchedule`. On the diskless tiebreaker the taint
  may **flap every ~10s** (`NodeStorageQuorumLost` / `NodeStorageQuorumRegained`),
  repeatedly evicting pods mounted on volumes that momentarily lose quorum.
  Workloads without that toleration stay `Pending`.
- Snapshots of the affected PVC fail (`VolumeSnapshot.status.readyToUse: false`,
  `SnapshotDeleteError` events); Velero backups including it go
  `PartiallyFailed` for as long as the wedge lasts.

Diagnose the minor -> resource mapping:

```sh
LS resource list -r <pvc-...>        # state + DRBD minor
# On the host, list interrupted processes (privileged pod, hostPID=true):
for d in /proc/[0-9]*; do
  [ "$(awk '{print $3}' "$d/stat" 2>/dev/null)" = D ] && \
    echo "${d#/proc/} $(cat "$d/comm") $(cat "$d/wchan")"
done
cat /proc/<drbdsetup-pid>/stack
```

Fix (same escalation as §6):

1. Move the LINSTOR control plane off the node and cordon it first (the
   controller/CSI/affinity pods tolerate `lost-quorum`).
2. Do **not** try `node reconnect`, `drbdadm down`, or killing the `D`-state
   `drbdsetup`; they hang on the same lock. `drbdadm down all` will not return.
3. `talosctl --nodes <node-ip> reboot --mode force --wait=false`. Expect the
   kernel restart to hang in `device_shutdown`; a **physical power cycle** was
   required in the 2026-11-06 case. Confirm with `node_boot_time_seconds` /
   `bootID`, not just ping.
4. After power-on LINSTOR re-creates the resource. In 2026-11-06 both diskful
   replicas came back `UpToDate` automatically (no `primary --force`, no data
   loss); check `drbdadm status <pvc-...>` on all three nodes.
5. The controller then works through a **backlog of snapshot deletions**
   (hundreds of `ACR: Deleted snapshot ...` lines, high CPU). During this,
   `ControllerPublishVolume` can return `DeadlineExceeded` and pods stay
   `ContainerCreating`. Let it drain; CPU drops and attaches succeed. Do not
   restart the CSI controller.
6. HA controller removes `drbd.linbit.com/lost-quorum` automatically once all
   resources have quorum. Only remove it manually if it persists after a clean
   `LS resource list`; then `kubectl uncordon`.
7. Verify with the §5 checklist and confirm there are no `D`-state processes.

Case study - 2026-11-06 (`scroop/lidarr-config`, 256 Mi):

- A `drbdsetup suspend-io 1017` was stuck in `D` since 2026-11-01, deadlocked
  with the mounted ext4 journal; the satellite stayed connected until the
  controller moved/restarted at 05:52 on 2026-11-06, then went `OFFLINE` for
  good.
- c-01 was quorum-tainted since 11-02, c-02 since 11-03, and `rpi-00` flapped
  the taint every ~10s. Most workloads were `Pending`/evicted.
- Forced reboot hung in `device_shutdown`; physical power cycle brought c-02
  back, all 48 resources reconciled, and both `lidarr-config` replicas were
  `UpToDate` without intervention.
- Prevention/follow-ups: treat repeated snapshot failures on one PVC as an
  early warning (the wedge predates the visible outage by days). The `rpi-00`
  tiebreaker satellite has 80+ liveness restarts (exit 143) and the node runs at
  ~99% memory requests, so its flapping can drop quorum on its own; stabilise
  it (liveness tolerance / memory headroom) before any storage-node reboot.
