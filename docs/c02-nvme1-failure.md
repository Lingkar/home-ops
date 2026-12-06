# c-02 NVMe controller failure (2 TB Kingston)

Status: drive dead, replacement/RMA pending (2026-11-22)
Host: `c-02` (amd64, Talos Linux v1.14.5, kernel `6.18.58-talos`)
Scope: the 2 TB NVMe used as the `ssd-lvm-thin` backing disk (`nvme1`)

This is the incident record for the **second** failure of this drive. The first
failure (2026-11-09) and its triage are kept in the private incident record; the
vendor-facing write-up with the full serial number is also kept there, because
this repository is public. The conclusions are repeated here so the operational
history is self-contained.

## Summary

The 2 TB Kingston NVMe in `c-02` has failed twice in 13 days with the same
signature: the controller stops answering admin commands, the namespace
disappears, and the drive becomes unusable until a full power cycle.

| | First failure | Second failure |
|---|---|---|
| Detected | 2026-11-09 16:48 | between 2026-11-21 03:30 and 2026-11-21 ~21:40 |
| Symptom | `state=dead`, namespace size 0 | `state=dead`, namespace size 0 |
| Kernel message | `nvme nvme1: Identify namespace failed (-5)` every 30 s | identical |
| SMART | not readable | not readable |
| Recovery | full power cycle on 2026-11-09 ~21:08 restored it | none yet |
| Uptime between failures | — | ~12 days |

The drive is not media-worn out: it passed the daily health check and completed
SMART long self-tests shortly before each failure, and no PCIe error counters,
temperature alarms or media-error counters were recorded. The evidence points to
a controller/firmware lockup rather than NAND wear or a host-side problem.

The same physical unit failed on 2026-11-09, was revived by a power cycle, and
failed again 12 days later. **Do not trust it even if it comes back again.**

## Identification

### Drive

| Field | Value |
|---|---|
| Model | KINGSTON `OM8TAP42048K1-A00` (2048 GB NVMe, M.2) |
| Serial | omitted (full serial in the private vendor record) |
| Firmware | `P4ER3B31` |
| PCI vendor / device ID | `0x2646` / `0x502d` (Kingston Technology) |
| PCI class | `0x010802` (NVMe controller) |
| PCI address (first failure) | `0000:65:00.0` |
| Max link speed reported | 16.0 GT/s (PCIe Gen4 capable) |
| Linux device | `/dev/nvme1`, namespace `/dev/nvme1n1` |
| Role | LVM volume group `vg1`, thin pool `vg1/thin` |

### Host

| Field | Value |
|---|---|
| Node | `c-02` (single-user homelab Kubernetes node) |
| OS | Talos Linux v1.14.5 |
| Kernel | `6.18.58-talos` |
| Container runtime | `containerd://2.3.7` |
| Other NVMe | Samsung `MZVLW256HEHP-000H1`, `nvme0` (system + `r-ssd-1`), healthy |

The system vendor, invoice number, purchase date and stated warranty period are
recorded in the private incident record and on the purchase invoice.

## First failure - 2026-11-09

### Evidence

```text
$ cat /sys/class/nvme/nvme1/state
dead
$ cat /sys/block/nvme1n1/size
0
$ dmesg -T | grep nvme1 | head -1
[Mon Nov  9 16:48:32 2026] nvme nvme1: Identify namespace failed (-5)
$ dmesg -T | grep nvme1 | tail -1
[Mon Nov  9 20:07:xx 2026] nvme nvme1: Identify namespace failed (-5)
```

- PCIe error-reporting counters: all zero
- Daily health check at 03:30 that day: **passed**
- Last SMART short / long self-tests: **completed**, 40 h / 43 h before the failure
- SMART not readable after the failure (controller does not respond)
- LVM reported the 1.15 TiB physical volume on `/dev/nvme1n1p7` as **missing**
- Thin pool `vg1/thin` became unusable; LINSTOR automatically set
  `DrbdOptions/SkipDisk=True` on all SSD-backed resources on `c-02`

### Recovery

A full power cycle of the machine at **2026-11-09 ~21:08** brought the
controller back. The namespace and partition table reappeared, the LVM PV was
found again, and the drive worked normally, with its data intact, for the next
12 days.

This "dead controller -> power cycle -> device works again" behaviour is the
main reason to treat this as a controller/firmware fault rather than NAND
wear-out.

## Second failure - 2026-11-21 / 2026-11-22

### Timeline (UTC)

| Time | Event |
|---|---|
| 2026-11-21 03:30 | daily health check explicitly tests `/dev/nvme1` and reports **PASSED** |
| 2026-11-21 ~20:23 | LINSTOR satellite still reports pool free space normally |
| 2026-11-21 ~21:40 | storage layer starts failing; LINSTOR control-plane reconnect storm begins |
| 2026-11-22 03:30 | daily health check **FAILS** on `/dev/nvme1` |
| 2026-11-22 04:00 | scheduled SMART short self-test **fails to start** on `/dev/nvme1` |
| 2026-11-22 ~08:20 | confirmed `state=dead`, namespace size 0, failure messages every 30 s |
| 2026-11-22 ~09:20 | drive still dead; no recovery attempted |

The same daily health check also failed once on **2026-11-17** and then passed
again on 2026-11-21. That job's logs were removed by the job history limit, so
the exact reason is unknown, but the unit has shown intermittent problems for
nearly two weeks.

### Evidence

```text
$ cat /sys/class/nvme/nvme1/state
dead
$ cat /sys/block/nvme1n1/size
0
$ dmesg -T | grep -i nvme1 | tail -3
[Sun Nov 22 08:17:57 2026] nvme nvme1: Identify namespace failed (-5)
[Sun Nov 22 08:18:27 2026] nvme nvme1: Identify namespace failed (-5)
[Sun Nov 22 08:18:57 2026] nvme nvme1: Identify namespace failed (-5)
```

Health-check job (`disk-health-c-02-29921970`, 2026-11-22 03:30):

```text
=== checking /dev/nvme0 ===
=== checking /dev/nvme1 ===
ERROR: /dev/nvme1 overall-health self-assessment not PASSED
```

SMART short-test job (`smartctl-short-c-02-29922000`, 2026-11-22 04:00):

```text
=== starting short self-test on /dev/nvme0 ===
OK: /dev/nvme0 self-test completed
=== starting short self-test on /dev/nvme1 ===
ERROR: failed to start short test on /dev/nvme1
```

For contrast, `nvme0` (the Samsung system SSD in the same machine) is `live`
and passes the same checks, so the host, cabling and power path are not the
common factor.

### LVM state

```text
WARNING: VG vg1 is missing PV 5Xre3L-xXFl-1cZk-9j8e-ORJz-C3qi-9Xotwo (last written to [unknown]).
WARNING: Couldn't find all devices for LV vg1/thin_tmeta while checking used and assumed devices.
WARNING: Couldn't find all devices for LV vg1/thin_tdata while checking used and assumed devices.

  /dev/nvme0n1p5  vg1  lvm2 a--  143.19g  84.00m     <- surviving second SSD
  [unknown]       vg1  lvm2 a-m    1.15t      0       <- dead NVMe
  vg1  2 PVs, 1.29t, wz-pn- (partial)

  [thin_tdata]    0     1.15t    linear  [unknown]
  [thin_tdata]  1.15t  <143.11g  linear  /dev/nvme0n1p5
  [thin_tmeta]   84.00m          linear  [unknown]
```

The thin-pool **metadata and 1.15 TiB of its data area are on the dead
namespace**, so the pool cannot be activated at all. The remaining 143 GiB
partition is on the second (healthy) SSD.

`kubectl linstor storage-pool list` still shows `c-02` `ssd-lvm-thin` as `Ok`
with ~968 GiB free. That is stale LVM metadata, not a working pool; the
satellite's own probe failures are the real state.

## Failure signature and analysis

Observed:

1. The controller remains enumerated on PCI (vendor/device IDs and firmware
   string readable in sysfs), but the kernel reports `state=dead` and cannot
   identify the namespace: `Identify namespace failed (-5)`, i.e. the admin
   command returns an I/O error.
2. Namespace size is `0`, so no block device exists; all partitions, filesystems
   and LVM PVs on it disappear.
3. SMART cannot be queried (controller does not answer admin commands), so no
   wear/lifetime data is retrievable while the fault is active.
4. A full power cycle restored the device once (2026-11-09), including all data.
   The same device failed again 12 days later with the identical symptom.
5. No PCIe error counters, temperature warnings, media-error or critical-warning
   counters were present before the failures. The daily health check evaluates
   SMART critical warning, media errors, percentage used > 90 %, available
   spare < 10 % and temperature; it passed on 2026-11-21 03:30.

Inference: this is an **NVMe controller or firmware lockup** that intermittently
removes the namespace, not NAND wear-out and not a host-side problem. The rapid
recurrence after a temporary recovery suggests a persistent defect in the unit.

## Impact

- The drive's data is inaccessible (pool metadata is on the failed namespace).
  Everything recoverable has to come from replicas on `c-01`.
- `c-02` cannot serve diskful replicas, so the cluster ran as a
  **single-replica** storage cluster from 2026-11-21 ~21:40.
- The control plane on `c-02` and the monitoring stack degraded as a secondary
  effect: all I/O was served by `c-01` over DRBD, which made the LINSTOR
  satellites on `c-01`/`rpi-00` miss their ping windows (reconnect storm), and
  Prometheus could not finish its WAL replay on a now network-backed volume.
- Single-replica volumes on `c-02` are lost: `llm/llm-model-qwen38-flash-next-iq3-xxs`
  (160 Gi) and `llm/llm-models` (40 Gi). Treat the model data as
  re-downloadable (it was already recreated after the 2026-11-09 failure).
- All replicated volumes are `UpToDate` on `c-01` (46 resources checked with
  `drbdsetup status`).

## Recovery path

1. RMA the drive with the vendor (evidence in the private report) and obtain a
   replacement 2 TB (or larger) NVMe now, rather than waiting for the RMA.
2. Replace `nvme1`. If the new drive has a different WWID, update
   `talos/node/c-02/05-raw-volume-ssd-0.yaml` (currently
   `eui.0026b73842ac11e5`) before applying the node config.
3. Rebuild `vg1`/`thin` on `c-02` (the authoritative data is on `c-01`):
   recreate the PV/VG/thin pool with the same names so the LINSTOR storage-pool
   definition (`ssd-lvm-thin` -> `vg1/thin`) stays valid.
4. Clear `DrbdOptions/SkipDisk` one canary resource at a time and let DRBD
   resync from `c-01`. Do not clear all resources at once, and do not do it
   while `c-01` or `rpi-00` is down.
5. After the resync, verify: `linstor node list` all Online, no
   `SkipDisk`/`Unknown` resources, `storage-pool list` with real free space,
   Prometheus healthy again.
6. Do not reboot, drain or force `drbdadm down` on `c-01` until `c-02` is back.

The detailed command sequence from the first recovery is in the private incident
record (`c02-nvme1-failure-triage.md`, sections 2b-3c).

## Warranty / RMA case

Key points for the vendor:

1. **Same unit, two failures in 13 days**, identical controller-level signature.
2. **Not wear-related**: daily health checks and SMART long tests passed before
   both failures; no critical warnings, media errors or temperature alarms.
3. **Temporarily recoverable**: a power cycle on 2026-11-09 restored the drive
   for 12 days, which is typical of a controller/firmware lockup.
4. **Host is fine**: the other NVMe in the same machine is healthy and passes
   the same tests.
5. **Intermittent history**: an additional health-check failure on 2026-11-17,
   between the two hard failures.

Questions for the vendor:

1. Is this serial covered by the warranty from the purchase date?
2. How to start an RMA, and is the OEM model covered through the vendor or
   directly by Kingston?
3. Is there a known issue with firmware `P4ER3B31` / the `OM8TAP4` series where
   the controller drops the namespace (`Identify namespace failed (-5)`)?
4. Is a firmware update available that addresses controller lockups?
5. What evidence is required with the return (job logs, `dmesg`, photos of the
   label)? The drive cannot provide SMART data in its current state.
6. If the same OEM model is unavailable, what equivalent 2 TB NVMe is
   recommended?

## Diagnostics appendix

All commands are read-only. `POD` is a privileged helper pod with the host
filesystem mounted at `/host`; the satellite container has the LVM/ZFS tools.

```sh
# controller / namespace state
cat /host/sys/class/nvme/nvme1/state          # dead
cat /host/sys/block/nvme1n1/size              # 0

# identity
cat /host/sys/class/nvme/nvme1/model          # KINGSTON OM8TAP42048K1-A00
cat /host/sys/class/nvme/nvme1/serial         # <- full serial in private record
cat /host/sys/class/nvme/nvme1/firmware_rev   # P4ER3B31
cat /host/sys/class/nvme/nvme1/device/vendor  # 0x2646
cat /host/sys/class/nvme/nvme1/device/device  # 0x502d

# kernel messages
dmesg -T | grep -i nvme1
# nvme nvme1: Identify namespace failed (-5)   (every 30 s)

# SMART (fails while the controller is dead)
smartctl -H /dev/nvme1
smartctl -t short /dev/nvme1

# LVM
pvs
vgs
lvs -a -o lv_name,vg_name,lv_size,lv_attr,seg_type,devices vg1/thin vg1/thin_tdata vg1/thin_tmeta
```

Job evidence (Kubernetes, namespace `piraeus-datastore`):

```sh
kubectl -n piraeus-datastore get job disk-health-c-02-29921970
kubectl -n piraeus-datastore logs job/disk-health-c-02-29921970
kubectl -n piraeus-datastore logs job/smartctl-short-c-02-29922000
```

## Notes

- `SkipDisk` is set automatically by LINSTOR when the backing volume reports an
  I/O error. It is a safety mechanism, not a configuration mistake; remove it
  only after the storage is healthy again.
- The public repository intentionally omits the full serial numbers; the
  vendor-facing copy with serials and purchase details is kept in the private
  incident record.
