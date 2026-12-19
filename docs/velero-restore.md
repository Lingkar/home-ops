# Velero restore procedure:
1. Suspend the relevant or all fluxcd kustomizations.
2. Scale down the application for which the PVC needs to be restored.
3. (If present) Remove the old to be restored PVC.
4. Run the velero create restore command: `velero create restore --from-backup ${TARGET_BACKUP} --include-namespaces ${TARGET_NAMESPACE}`
5. Scale up the application for which the PVC needs to be restored.
6. Monitor and validate that the restore was successful.
7. Resume the relevant or all fluxcd kustomizations.

## Node placement (`rpi-00`)

Velero's node-agent DaemonSet and data-mover pods run only on the storage nodes
(`c-01`/`c-02`); `rpi-00` is excluded via `nodeAgent.affinity` and `loadAffinity`
in `kubernetes/infra/velero/_base/values.yaml`. Backups and restores are steered
to the storage nodes, while workloads consuming the volumes may still schedule on
`rpi-00` and attach the LINSTOR volume diskless.

Because all storage classes use `WaitForFirstConsumer`, the node-agent ConfigMap
sets `restorePVC.ignoreDelayBinding: true`. Without it Velero waits for the
restored workload pod to schedule and pins the restore pod to that node; if that
node is `rpi-00` the restore stalls because there is no node-agent there.

This relies on LINSTOR PVs having no `nodeAffinity` and the storage classes having
no `allowedTopologies` (checked 2026-12-19). If topology constraints are ever added,
revisit `ignoreDelayBinding`: Velero may complete the restore on `c-01`/`c-02`
while the restored workload cannot mount the volume.

## Verification

- `kubectl -n velero get datauploads` / `datadownloads`: `status.node` should be
  `c-01` or `c-02`.
- `kubectl -n velero get ds node-agent`: 2 desired/ready, none on `rpi-00`.
- Restore pods should run on `c-01`/`c-02` (the storage nodes).
- After the first post-change backup, confirm `forgejo/cnpg-forgejo-1` and
  `ntfy/ntfy` also complete on `c-01`/`c-02` (their history includes `rpi-00`).
