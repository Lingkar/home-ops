# DRBD upstream issue map (LINSTOR incidents)

Maps each DRBD-level symptom captured in this cluster to a `LINBIT/drbd`
issue, so triage starts from the tracker instead of from the stacks. Status
checked **2026-12-06**. Issue numbers and titles move; re-check before filing.

Incident versions: DRBD kernel module **9.3.4**, GIT-hash
`e59b287b199f7224468af85b68a10e83c68213f5` (most upstream matches below report
the same hash), drbd-utils 9.34.3, kernel `6.18.58-talos` (Talos v1.14.5),
LINSTOR 1.35.2, Piraeus CSI 1.13.0. At the time of writing `drbd-9.3.5`
(tagged 2026-11-17) is the latest stable release.

See also:

- `docs/linstor-suspend-io-deadlock.md` - deep dive and issue draft for the
  `bdev_freeze` deadlock, the only symptom with no upstream report.
- `docs/linstor-recovery.md` - operational runbook that produced the evidence.
- `docs/linstor-orphan-cleanup.md` - Phase 5 device-less kernel resources.

## Summary

| Symptom | Local source | Upstream | Notes |
|---|---|---|---|
| `suspend-io` stuck in `bdev_freeze`/`super_lock`; node wedged | `linstor-suspend-io-deadlock.md` | none; #159 is a sibling | File a new issue; guard unchanged in 9.3.5 |
| `Current UUID of peer does not match my exposed UUID`; diskless tiebreaker `Connecting` | `linstor-recovery.md` §7 | #157 | Same 9.3.4 build; needs `down`/`up`, not just reconnect |
| Both replicas `UpToDate` with real KiB-scale divergence | `linstor-recovery.md` §3.4 | #145, #154, #169; caveats #155, #166 | #145 matches topology; #154 matches Talos + 3 replicas |
| `WFBitMapS` never clears after `primary --force` | `linstor-recovery.md` §3.3 | #148, #158, #149 | #158: `invalidate` cannot recover a 0-bit Inconsistent target |
| Device-less kernel resource, `StandAlone`, `BrokenPipe` loop | `linstor-orphan-cleanup.md` Phase 5 | #151 (partial) | Local trigger is a failed LINSTOR shutdown |
| Rejoin/resync storms; full-bitmap resyncs | `linstor-recovery.md` §6/§8 | #143, #168, #164 | Read before rejoining a storage node |
| Primary force-demoted after equal-UUID reconnect | `linstor-recovery.md` §2 | #153 | Local event was two nodes down: expected, not this bug |
| Repeating size alignment before the wedge | `linstor-suspend-io-deadlock.md` | #164, #165 | #164 is the size-flip path; #165 is grow + verify mismatch |

## No upstream report: the `bdev_freeze` deadlock

Searches for `bdev_freeze`, `super_lock`, `freeze` and `device_shutdown` in
`LINBIT/drbd` return no matching report as of 2026-12-06. #159 (9.3.4,
`drbd_suspend_io` D-state) is the closest, but its trigger and stack differ:
attach of a local disk plus a udev `probe-bcache` read and a second resource's
`conn_disconnect`. It is a sibling, not a duplicate.

Action: file the draft in `docs/linstor-suspend-io-deadlock.md`. The issue
should say that the guard is unchanged in 9.3.5 and that the trigger is any
active suspension, not only a resize.

## #157 - diskless peer UUID mismatch

What it reports: after a reconnect, a diskless peer goes `StandAlone` with
`Current UUID of peer does not match my exposed UUID` for one volume, while
another volume of the same resource is accepted as older data. A manual
`connect` recovers it; there is no split-brain message.

Why it matters here: this is exactly `docs/linstor-recovery.md` §7. In our
case a manual `connect` was not enough; `disconnect` + `down` + `up` on the
diskless tiebreaker was required to recreate the resource with the current
UUID. That is a useful extra data point for the issue.

Action: comment with the local sequence and the fact that `down`/`up` was
needed.

## #145 / #154 / #169 - "UpToDate" replicas that are not equal

What they report:

- #145: a diskful secondary rejoins after a clean shutdown; the handshake
  decides `no-sync by rule=lost-quorum` and clears the surviving primary's
  non-empty bitmap (#145 uses 2 diskful + 1 diskless tiebreaker, LVM thin).
- #154: same rule on 9.3.4 with 3 diskful replicas on Talos 6.18.x; a paused
  full resync is dropped, the node becomes `UpToDate`, and online verify later
  finds 851 differing ranges.
- #169: a paused resync cancelled by `__cancel_other_resyncs()` leaves the
  whole bitmap set on `UpToDate` peers; a disconnect/connect clears it.

Why it matters here: `docs/linstor-recovery.md` §3.4. A constant 12 KiB
out-of-sync with both replicas `UpToDate` proved to be 3 genuinely different
4 KiB blocks on `netbird-var`. Our trigger was a **satellite pod restart**
(pod-IP change), not a clean node shutdown, which widens the trigger surface
described in #145/#154.

Caveats from the same tracker: #155 shows the verify counter can stay above
zero even when there are no mismatches; #166 shows the inverse on 9.3.5-rc.1
(checksum resync leaves stale blocks while verify reports nothing). Do not
treat a counter-only PASS as proof of parity.

Action: comment on #145/#154 with the satellite-restart trigger and the 3-block
case. If a repair leaves the bitmap fully set, that is #169.

## #148 / #158 / #149 - resync stuck in `WFBitMapS`/`WFBitMapT`

What they report: #148 is a resync that hangs after `unsecured-resync` when the
sync source loses a diskless primary (5 of 14 rounds); #158 is a refused second
handshake that leaves a 0-bit `SyncTarget` `Inconsistent` and notes that
`invalidate` cannot recover it; #149 is a multi-source resync stall where both
sides disagree on the out-of-sync bit count.

Why it matters here: `docs/linstor-recovery.md` §3.3 describes `WFBitMapS`
persisting after `primary --force`; the workaround was to disconnect/connect
from the secondary. #158 is the relevant warning if a repair target is
`Inconsistent` with a zero bitmap: `invalidate` will not fix it.

Action: attach the kernel logs if this recurs.

## #151 - `StandAlone` link that is never retried

What it reports: a failed cluster-wide state change (`Need access to UpToDate
data`) leaves a healthy Secondary-Secondary link `StandAlone`, not retried,
while the other link stays healthy. A manual `connect` fixes it.

Why it matters here: `docs/linstor-orphan-cleanup.md` Phase 5. A resource with
zero replicas but a device-less kernel resource keeps logging
`conn( Connected -> BrokenPipe )` about every 10 s and never settles. The
local trigger is a failed LINSTOR shutdown (`StorageException: Shutdown of the
DRBD resource ...`), but the DRBD-side behaviour (link stays `StandAlone`, no
retry) is what #151 describes.

Action: comment with the LINSTOR-side cause so the report has a second trigger.

## #143 / #168 / #164 - node rejoin and resync storms

- #143: after a reboot, the handshake picks the `Outdated` node as sync source;
  it refuses, the cluster-wide change aborts with `rv=-19`, and it retries
  ~13x/s. Recovery is `connect --discard-my-data`. This is the one to read
  before rejoining a storage node.
- #168: a rejoining Secondary that is already `SyncTarget` of another peer gets
  the whole bitmap set; a 120 GiB volume with ~19 MiB of difference was copied
  in full.
- #164: a diskless node sends `u_size 0` with a non-zero `d_size`, so diskful
  peers drop their user size and grow past it. This is a plausible explanation
  for a repeating size alignment/flip.

Action: read #143/#168 before the next c-02 rejoin; capture logs if either
pattern appears. Use #164 to explain a repeating `Aligning ...` line.

## #153 - equal-UUID reconciliation demotes the Primary

What it reports: after a short network outage with no writes, equal current
UUIDs plus stale out-of-sync bits on a Secondary make DRBD choose that
Secondary as `SyncSource` and force the Primary to `Secondary`, failing I/O.

Why it matters here: `docs/linstor-recovery.md` §2 (`VolumeWithoutQuorum`
force-demotion) looks similar but was caused by two nodes being unavailable at
the same time, which is expected behaviour. That event is not evidence for
#153. The distinction is worth keeping in the runbook.

## #164 / #165 - size alignment and verify mismatches

#164 explains a size flip from a diskless peer (`Peer sets u_size to 0`).
#165 reports that an online grow with `--assume-clean` and internal metadata
leaves the old metadata superblock in the data area, producing exactly one
verify out-of-sync block per grown resource.

Why it matters here: the 2026-11-01 timeline shows repeated
`Aligning ... from 262240 KiB to 266240 KiB` immediately before the wedge, and
§3.4 found 3 mismatched 4 KiB blocks. If the repeated alignment recurs, check
`DrbdOptions/ExactSize` and treat #164 as the first hypothesis. If a grown
volume verifies with one mismatch at a stable offset, check #165 before
resyncing.

## What to comment on, and where

- **File new**: the `bdev_freeze`/`super_lock` deadlock (draft lives in
  `docs/linstor-suspend-io-deadlock.md`).
- **Comment on #157**: `down`/`up` was required, not just `connect`.
- **Comment on #145/#154**: satellite pod restart (pod-IP change) also triggers
  the divergence; include the 3-block `netbird-var` result.
- **Comment on #151**: the local trigger was a failed LINSTOR shutdown.
- **Read #143/#168 before** the next storage-node rejoin.
- **Check #164/#165** if the `Aligning` loop or a single-block verify mismatch
  reappears.

## Evidence to capture next time

Record these before any reboot, because the power cycle destroys the state:

1. Versions: `drbdsetup --version`, `/sys/module/drbd/version`,
   `uname -r`, the Talos DRBD extension version, LINSTOR/CSI images.
2. What started the operation: snapshot/`suspend-io` initiator, and the command
   that enforced a resync (`invalidate`, `invalidate-peer`, `primary --force`,
   `connect --discard-my-data`, LINSTOR action).
3. Mount state of the affected volume on each node.
4. `drbdsetup status <res> --json` (or `drbdadm status`): role, disk state,
   `suspended:`, `blocked:`, `quorum:`, `replication:`, out-of-sync.
5. `dmesg` markers: `susp-io`, `susp-uuid`, `Began resync`, `uuid_compare`,
   `conn(`, `disk(`, hung-task warnings.
6. D-state stacks: `/proc/<pid>/stack` for `drbdsetup`, `drbd_r_*`,
   `jbd2/drbd*`, `lvm`.
7. LINSTOR state: `node list`, `resource list`, `snapshot list`,
   `error-reports list`.
8. What recovery was required (reconnect, satellite restart, reboot, power
   cycle).

## Not DRBD

- The 2 TB NVMe controller failure in `c-02` is a hardware/firmware fault, not
  a DRBD issue. DRBD only amplified the impact
  (`docs/c02-nvme1-failure.md`).
- Leaked LINSTOR snapshots belong to `piraeusdatastore/linstor-csi#286`/`#290`
  and `LINBIT/linstor-server#440` (`docs/linstor-snapshot-gc.md`).
- `VolumeWithoutQuorum` evictions and `lost-quorum` taint flapping are the
  LINSTOR HA controller, though the DRBD reconnect behaviour feeding them is
  covered by #153/#154.

## Maintenance

Re-check the tracker before filing or commenting. When a fix lands, record the
release here and in `docs/linstor-suspend-io-deadlock.md`, and bump the Talos
DRBD extension only once the packaged version contains it.
