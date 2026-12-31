# Forgejo

Self-hosted git forge. Namespace `forgejo`, chart
`oci://code.forgejo.org/forgejo-helm/forgejo` (17.3.3 = Forgejo 15.0.12),
web UI at `https://git.buijnsters.com`, git over SSH at
`git@git.buijnsters.com:owner/repo.git`.

| Piece | Location | Notes |
| --- | --- | --- |
| Flux Kustomization | `kubernetes/clusters/home/apps/forgejo.yaml` | `apps` ExternalArtifact, `components: common, cnpg-backup, cnpg-backup-schedule` |
| Manifests | `kubernetes/apps/forgejo/_base/` | |
| Values | `kubernetes/apps/forgejo/_base/values.yaml` | `app.ini` sections map 1:1 under `gitea.config.*` |
| Database | CNPG `Cluster` `cnpg-forgejo` | 1 instance, `2Gi` `ssd-lvm-thin-2`, barman backups (see `cnpg-backup-restore.md`); DB/user is `app` (CNPG initdb default) |
| Data | PVC `forgejo-data`, `20Gi` `ssd-lvm-thin-2` | repos, LFS, attachments, `app.ini`, SSH host keys |
| Web route | HTTPRoute `forgejo` | `internal` Gateway, port 3000 behind TLS |
| SSH route | TCPRoute `forgejo-ssh` | `internal` Gateway listener `ssh` (TCP :22) -> service `forgejo-ssh` :22 -> container :2222 |
| Actions runner | `helmrelease-runner.yaml` + `values-runner.yaml` | forgejo-runner + runner-k8s-plugin; jobs run as k8s pods (see below) |

The gateway TCP listener lives in `kubernetes/infra/network/cilium-gateway/_base/internal.yaml`.
TCPRoute is only served as `gateway.networking.k8s.io/v1`, so the chart's own
`tcpRoute.enabled` is **not** used (its template renders the deprecated `v1alpha2`).
Renovate is pinned below Gateway API `1.7.0` because Cilium 1.20 only knows 1.6.x —
bump Cilium first, then lift the pin in `renovate.json`.

The Cilium operator checks for the optional `tcproutes` CRD **once at startup**. TCPRoute
only became `v1` in Gateway API 1.6.0, so after bumping the `gateway-api-crds` bundle
restart the operator — otherwise the route stays unattached (`attachedRoutes=0`, no
`:22` listener in the gateway's CiliumEnvoyConfig):

```sh
kubectl -n kube-system rollout restart deployment/cilium-operator
```

## Admin user

Created by the chart's `configure-gitea` init container from the SOPS secret
`forgejo-admin` (keys `username`, `password`; user `lingkar`).
`passwordMode: keepUpdated` means the secret wins on every pod restart: rotate by
decrypting, editing, re-encrypting, and restarting the pod.

```sh
# read the current credentials
sops -d kubernetes/apps/forgejo/_base/forgejo-admin.sops.yaml

# rotate: change the password, then restart
sops kubernetes/apps/forgejo/_base/forgejo-admin.sops.yaml
kubectl -n forgejo rollout restart deploy/forgejo
```

Registration is disabled (`service.DISABLE_REGISTRATION=true`) and anonymous users
cannot see anything (`REQUIRE_SIGNIN_VIEW=true`).

## Forgejo Actions

`[actions] ENABLED=true`, executed by the `forgejo-runner` HelmRelease (chart
`oci://git.erwanleboucher.dev/eleboucher/charts/forgejo-runner` 13.3.1, source
`source-runner.yaml`). The runner daemon connects to `forgejo-http:3000`; the
`runner-k8s-plugin` native sidecar turns every job into a Kubernetes pod in this
namespace — no Docker daemon is involved. (DinD was rejected deliberately: on
Talos its dockerd escapes the pod cgroup, so memory pressure makes the OOM
controller kill Cilium instead of the job; see
https://simonshine.dk/articles/evaluating-the-kubernetes-native-forgejo-ci-runners/ .)

| Piece | Location | Notes |
| --- | --- | --- |
| Registration | `forgejo-runner-secret.sops.yaml` | `uuid` + `token`; the chart mounts the secret and passes both to the daemon |
| Values | `values-runner.yaml` | runner image `data.forgejo.org/forgejo/runner:13.2.2` (chart default), plugin image = chart appVersion; capacity 1 |
| Job pods | created by the plugin | label `app.kubernetes.io/managed-by=forgejo-runner`; podspec `podspec-ubuntu.yaml` serves labels `ubuntu-latest`/`default`: catthehacker/ubuntu:runner-24.04, non-root `runner` user (NOPASSWD sudo), digest-pinned, fsGroup 1001, amd64, 250m/512Mi with a 2Gi ceiling |

The job image is pinned by tag+digest; Renovate cannot see inside `podSpecs`,
so bump it manually: look up the current index digest
(`https://hub.docker.com/v2/repositories/catthehacker/ubuntu/tags/runner-24.04/`
or `docker buildx imagetools inspect <image>`), then update `values-runner.yaml`.

Registration was done once, offline and idempotently (rotate = re-run with the
same first 16 secret chars + a new last 24, update the SOPS secret, restart the
deployment):

```sh
kubectl -n forgejo exec -it deploy/forgejo -c forgejo -- forgejo forgejo-cli actions generate-secret
kubectl -n forgejo exec -it deploy/forgejo -c forgejo -- forgejo forgejo-cli actions register \
  --name forgejo-runner --secret <40-hex>   # prints the uuid
```

Workflows live in `.forgejo/workflows/` and pick the runner via
`runs-on: ubuntu-latest` (or `default`). Config changes do **not** roll the pod
(no stakater/reloader; the daemon keeps its in-memory config): after changing
`values-runner.yaml`, run `kubectl -n forgejo rollout restart deploy/forgejo-runner`.

Troubleshooting:

- Runner offline at `/admin/actions/runners` → `kubectl -n forgejo logs deploy/forgejo-runner -c runner`
  (plugin: `-c k8s-plugin`); `failed to fetch task` on DNS hiccups is harmless, it retries.
- Job stuck at "asks for runner" → `runs-on` label not in `runner.labels`.
- `Websocket Ping failed ...` at the end of a healthy job is normal plugin teardown noise.

## Common commands

```sh
k -n forgejo get hr,pods,pvc,httproute,tcproute

# admin CLI (container name is `forgejo`)
k -n forgejo exec -it deploy/forgejo -c forgejo -- forgejo admin user list
k -n forgejo exec -it deploy/forgejo -c forgejo -- forgejo admin user create \
  --username alice --password '<pw>' --email alice@example.com --must-change-password

# SSH sanity check from the LAN
ssh -T git@git.buijnsters.com
```

## Upgrades

Renovate owns the chart tag (`source.yaml`) and the image tag follows the chart's
`appVersion`; leave both alone. Forgejo runs migrations on start, so before merging a
**major** chart bump read the chart's Upgrading section
(artifacthub.io/packages/helm/forgejo-helm/forgejo) — v14 removed the bundled
Postgres, for instance. The Deployment uses `Recreate`, so expect a short outage.

## Backups & restore

- Database: weekly full + continuous WAL to Hetzner S3 via the shared
  `components/cnpg-backup` — restore steps in `cnpg-backup-restore.md`.
- Repos/LFS/attachments: Velero snapshots the PVC nightly and weekly
  (`pv-snapshots-remote-*`), restore via `velero-restore.md`.
- SSH host keys live under `/data`, so they survive both restores; the UI will not
  re-prompt for a changed host key after a restore.
- `app.ini` and `SECRET_KEY`/`INTERNAL_TOKEN` also live on the PVC. A PVC restore from a
  different point in time than the database will invalidate sessions but not data.

## OIDC login (Keycloak)

Login via Keycloak (realm `infra`) through the chart's `gitea.oauth` source
`keycloak` in `values.yaml`. The client is managed by OpenTofu
(`tofu/keycloak/clients.tf`); the chart reads the generated secret from
`forgejo-oidc.sops.yaml` (handoff copy — rotation: `docs/keycloak.md`). The
init container runs `admin auth add-oauth` on every start; first OIDC login
auto-provisions the account (`oauth2_client.ENABLE_AUTO_REGISTRATION`), while
local registration stays disabled — Keycloak is the gate.

## Deliberately not enabled yet

- **S3 storage**: LFS/attachments stay on the PVC; moving them to Garage would need
  `[storage.*]` config plus a Garage bucket key in SOPS.
- **Netpol**: commented out repo-wide; when it lands, allow ingress from `network`
  on 3000/2222 and egress to kube-dns and `cnpg-forgejo-rw:5432`.
- **Valkey**: chart defaults (memory session/cache, level queue) are fine for a
  single-user instance.
