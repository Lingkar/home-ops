# AGENTS.md

GitOps homelab: Kubernetes (Talos Linux) + Flux CD. `main` branch is live; Flux reconciles the running cluster from this repo.

## Critical environment setup

- **All CLI tools come from `mise`** (`.mise.toml` pins exact versions of task, flux, sops, age, topf, talosctl, helm, helmfile, kubectl, kustomize, kubeconform, yq, jq, cilium-cli, pre-commit). Run `mise` before using tools; do not assume system-installed versions.
- **Credentials/keys live OUTSIDE this repo**, in the sibling directory `../home-ops-secrets/` (`age.key`, `kubeconfig`, `talos` dir only `talosconfig`). `KUBECONFIG`, `SOPS_AGE_KEY_FILE`, `TALOSCONFIG` env vars point there (set by `.mise.toml`). Anything needing cluster access or SOPS decryption silently fails without this dir.
- **Git worktrees**: `.mise.toml` resolves `../home-ops-secrets` relative to the checkout containing it, so from a worktree under `.opencode/worktrees/` the path breaks. A local (gitignored) symlink `.opencode/worktrees/home-ops-secrets -> ../../../home-ops-secrets` makes it resolve from any worktree. Without it, talosctl/kubectl silently fall back to `~/.talos/config` / `~/.kube/config` (the stale Sep-2025 talos config with dead endpoints was archived to `~/.talos/config.stale-2025-09.bak` on 2026-12-13).
- The empty `kubeconfig/` directory in the repo root is **not** used; the real kubeconfig comes from the sibling dir.

## Command runner

`task` (go-task). Run `task --list`. Key tasks:
- `task reconcile` — force Flux to pull changes (precondition: flux-cli + kubeconfig).
- `task talos:render`, `task talos:talosconfig`, `task talos:apply-dry-run`, `task talos:apply`, `task talos:apply-node HOST=…`, `task talos:upgrade-node HOST=…`, `task talos:upgrade-k8s`, `task talos:nodes`, `task talos:clusterinfo`, `task talos:kubeconfig`, `task talos:reset`.
- `task bootstrap:talos` / `task bootstrap:apps` — bootstrap only, not for day-to-day.

## How manifests are wired

- Flux-instance syncs path `kubernetes/clusters/home` from the `main` branch GitRepository.
- `kubernetes/clusters/home/artifacts.yaml` defines an **ArtifactGenerator** producing two ExternalArtifacts: `infra` (copies `kubernetes/infra/**` + `kubernetes/components/**`) and `apps` (copies `kubernetes/apps/**` + `kubernetes/components/**` + `kubernetes/utils/**`).
- `kubernetes/clusters/home/ks.yaml` contains the two root Kustomizations (`infra`, `apps`) that point at `./kubernetes/clusters/home/{infra,apps}`.
- Each app/component gets **two things**: a Flux `Kustomization` object in `kubernetes/clusters/home/{apps,infra}/<name>.yaml` (path `./<name>/_base`, component `../../components/common` or `../../../components/common` for infra, `sourceRef: ExternalArtifact {apps,infra}`, `targetNamespace`) plus the manifests themselves in `kubernetes/{apps,infra}/<name>/_base/`.
- To add an app: create `kubernetes/apps/<name>/_base/kustomization.yaml` + manifests, create `kubernetes/clusters/home/apps/<name>.yaml`, and add it to `kubernetes/clusters/home/apps/kustomization.yaml`.
- `kubernetes/components/common` is a shared kustomize Component (creates Namespace, HelmRepositories, cluster-secrets). It currently has netpol commented out.
- Common component pattern: `configMapGenerator` produces `values-<name>` ConfigMaps carrying `values.yaml`; HelmReleases consume them via `valuesFrom`; `kubernetes/utils/helm/kustomizeconfig.yaml` wires name references.
- `${SECRET_DOMAIN}` is a placeholder substituted by Flux via `postBuild.substituteFrom` of the `cluster-secrets` secret. Use it in hostnames (e.g. `ntfy.${SECRET_DOMAIN}`) — never hardcode the domain (currently `buijnsters.com`).

## Resource requests and limits

- `limits.memory` must equal `requests.memory`. Never set a larger memory limit and never omit one. When reconciling an existing workload, raise the request to the current limit rather than lowering the limit.
- Never set `limits.cpu`. Omit the key entirely; use `limits.cpu: null` only to override a chart default that injects a CPU limit, and drop it again when the chart renders `resources` verbatim — a stored `null` deserialises to a zero quantity and breaks drift detection (cf. `fix(zigbee2mqtt): drop null cpu limit`).
- Every container sets `resources.requests`; size it with `docs/krr-rightsizing.md` (KRR `simple` already emits request == limit and no CPU limit — don't widen it afterwards). Rationale, per-workload shapes and the drift caveat: `docs/resource-requests-limits.md`.
- `task lint:resources` enforces the two invariants over `kubernetes/**` and runs in pre-commit. It only checks files you stage locally: Renovate and the stub CI do not.

## Secrets: SOPS + age

- Encrypted files end in `.sops.yaml` (rules in `.sops.yaml`: talos files fully encrypted; kubernetes/bootstrap files encrypt only `data|stringData|spec`). Never commit plaintext secrets or the age key.
- Decrypt for reading with `sops -d <file>` (needs `../home-ops-secrets/age.key`). To add/update a secret, edit as an sops file. Renovate and codespell pre-commit both ignore `*.sops.*`.
- Version/image updates always come through `renovate:` annotations (see `talos/topf.yaml`, helm/container comments). Don't hand-bump versions outside the rename convention.

## Talos cluster

- 3 nodes: `rpi-00` 192.168.68.252 (arm64, worker, Raspberry Pi), `c-01` 192.168.68.253 (amd64, control plane, VIP `192.168.69.5`), `c-02` 192.168.68.254 (amd64, worker). Cluster endpoint `https://192.168.69.5:6443`.
- Storage (Piraeus/LINSTOR): `c-01` and `c-02` are storage nodes (label `piraeus.io/storage: true`); `rpi-00` is not.
- DRBD health: use `drbdsetup status <res> --json` inside a satellite pod for kernel truth (LINSTOR resources have no `drbd.conf`; `drbdadm` only warns). Non-zero `out-of-sync` can be real divergence even when both replicas show `UpToDate` — confirm with `drbdsetup verify <res> <peer-id> <vol>` (detects only, never resyncs) and repair by invalidating the stale replica (`drbdsetup invalidate <minor> --sync-from-peer-node-id=<id>`); see `docs/linstor-recovery.md` §3.4. Restart storage satellites one at a time — pod-IP changes sever every DRBD connection.
- Node config = `talos/topf.yaml` (versions, renovate-managed) + `talos/secrets.sops.yaml` (encrypted); patch tree `talos/{all,control-plane,worker,node/<host>}/`; image-factory schematics in `talos/schematics/` referenced via `schematicId: "@schematics/<host>.yaml"`.
- Upgrade flow: bump versions in `talos/topf.yaml`, then `task talos:render` (optional, offline check), then apply/upgrade **control plane `c-01` first**, then workers `c-02` → `rpi-00` one at a time, then `task talos:upgrade-k8s`. Full runbook (drain, `drbdadm down`, pitfalls): `docs/talos-upgrade.md`.
- Note `.mise.toml` will install a talos CLI that may be newer than the cluster version in `talos/topf.yaml` — they are independent.

## Validation

- No useful CI — `.github/workflows/ci.yaml` is a stub. Renovate (GH Actions on a 4-hour cron) is the real automation; it auto-applies patch+minor+digest bumps and raises PRs for majors.
- Local checks: `pre-commit run --all-files` (trailing-whitespace, yaml, codespell, semgrep secrets scan, k8s resource conventions). `task validate` runs kustomize build + kubeconform over the simulated Flux artifact layout; `task lint:scripts` shellchecks `scripts/`. `kubeconform` is available via mise for schema validation.
- Commit style is conventional (`fix(helm):`, `chore(container):`, `feat(helm):`) — match it.

## Comments

- Only add comments when they really add value: a non-obvious invariant, a gotcha, or a pointer to a runbook or issue. Do not restate what the code does or explain why a field was added — that belongs in the commit message. When in doubt, leave the comment out.

## Git push policy

- Agents must NEVER push to any remote or merge PRs. Commit locally directly on `main` (do not create feature branches); the user reviews the commits and pushes.
- When work is ready: report the commit hashes and stop; the user reviews and pushes.
- NEVER apply changes directly to the cluster (no `kubectl apply/patch/edit`, `kubectl set image`, etc.). All cluster changes must go through commits reconciled by Flux. Read-only `kubectl` and `task reconcile` (forces Flux to pull repo state) are fine.

## Concurrent agents (shared checkout)

- Multiple agents AND the user commit to this checkout's `main` **concurrently**. New commits can land between your own git operations — never assume you are the only writer.
- Before ANY history-rewriting operation (`git commit --amend`, `git reset`, `git rebase`, `git cherry-pick`, anything moving branch pointers), verify HEAD is still the commit you expect (`git log -1`, compare the hash you created). Never amend a commit you have not just verified is HEAD.
- When in doubt, prefer an **additive follow-up commit** over `--amend`: in a shared checkout, amend is the dangerous operation.
- Immediately before committing, check `git status` / `git log`: if commits you did not make have appeared, another agent is active — stage ONLY your own files with explicit pathspecs (never `git add -A` or `git add .`), and report the collision in your final message instead of fighting over the branch.
- If an amend/reset already hit someone else's commit: **stop rewriting**. Repair by resetting to your own commit, then cherry-picking the other commits on top; verify their work byte-identical afterwards (`git range-diff`, targeted `git diff`). The reflog holds everything — nothing is truly lost, but verify, don't assume.

## Doc pointers

- `docs/` has ops runbooks: `talos-upgrade.md` (upgrade order: control plane first, then workers, then `upgrade-k8s`), `velero-restore.md`, `managing-garage.md`, `control-plane-shutdown.md` (drbdadm down before storagenode shutdown), `linstor-recovery.md` (satellite offline, quorum loss / Outdated volumes, stuck `drbdadm down`), `zfs.md`, `resource-requests-limits.md` (memory request == limit, no CPU limit).
- `logs.md` is a running TODO/notes file (netpol rollout strategy, known issues). `toolkit/` has throwaway debug manifests. `tmp/`, `.private/`, `.venv/` are gitignored local scratch.
