# tofu/keycloak — Keycloak realm + client configuration (OpenTofu)

OpenTofu owns everything the Keycloak operator's CRDs cannot declare yet —
the `infra` realm, its `admin`/`dev` groups, the `groups` client scope +
group-membership mapper, the `llm-gateway` audience scope + mapper
(agentgateway), the realm default/optional-scope assignment — **and the OIDC
clients** (harbor, forgejo, opencode-cli), via the reusable module
`tofu/modules/oidc-client`. One owner per object; the clients were
`KeycloakOIDCClient` CRs until 2026-12-31 (the CRD cannot enforce PKCE, set
`baseUrl`/`rootUrl`, or express the `federated-jwt` authenticator —
keycloak/keycloak#55712). See `docs/keycloak.md` for the ownership map, the
secret handoff and the Harbor/Forgejo steps.

This module is **not** Flux-managed. Run it manually from a workstation.

## Ordering rule

Realm default scopes are **not retroactive**, and tofu creates independent
resources in parallel: on a fresh apply a client could be created before the
scope assignment lands and miss the `groups` default. The client modules carry
an explicit `depends_on` on `keycloak_client_scope_assignments.realm_defaults`
(the one place an explicit ordering earns its keep — the assignment has no
natural reference into the client). Plan §5 Phase 2 / §6.1.

## Prerequisites

### 1. Garage state bucket + key

State lives in a Garage bucket exposed at `s3.buijnsters.com` by the
internal-Gateway HTTPRoute (`kubernetes/infra/garage/_base/httproute.yaml`).
Create the bucket and a dedicated key (per `docs/managing-garage.md`); the
secret is printed once — capture it:

```bash
kubectl -n garage exec -it garage-0 -c garage -- ./garage bucket create tofu-state
kubectl -n garage exec -it garage-0 -c garage -- ./garage key create tofu
kubectl -n garage exec -it garage-0 -c garage -- ./garage bucket allow tofu-state --key tofu --read --write --owner
```

Record the **Key ID** and **Secret** from `key create` — they become
`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` below.

### 2. Keycloak client credentials

The provider authenticates as the `keycloak-operator` service-account client
(Secret `kc-infra-admin` in `keycloak-system`). Export without echoing:

```bash
export KEYCLOAK_CLIENT_ID=$(kubectl -n keycloak-system get secret kc-infra-admin -o jsonpath='{.data.client-id}' | base64 -d)
export KEYCLOAK_CLIENT_SECRET=$(kubectl -n keycloak-system get secret kc-infra-admin -o jsonpath='{.data.client-secret}' | base64 -d)
```

> If the SA lacks realm-management rights, grant the needed `realm-management`
> roles once via the console (plan §1d). A dedicated `tofu` SA is a hardening
> option (plan §6.5).

## Run

```bash
cd tofu/keycloak
export AWS_ACCESS_KEY_ID=<garage key id>
export AWS_SECRET_ACCESS_KEY=<garage secret>
# KEYCLOAK_CLIENT_ID / KEYCLOAK_CLIENT_SECRET from above

tofu init    # downloads the keycloak provider + initializes the S3 backend
tofu plan
tofu apply
```

`.terraform.lock.hcl` is committed; `.terraform/` and state are gitignored.

## State backend (Garage) — known limits

- `region = "garage"` matches Garage's `[s3_api] s3_region`; **path-style** is on
  (no wildcard DNS for `*.s3.buijnsters.com`).
- **No locking**: Garage has no conditional writes (`If-None-Match`), so
  `use_lockfile` cannot work — it is `false`. Run one `tofu` at a time.
- **No versioning**: Garage does not version objects, so there is no rollback
  net. Pull a backup if you want one: `tofu state pull > backup-$(date +%F).tfstate`.
- State contains the Keycloak client secret → keep the bucket/key access-controlled;
  never commit state.

## Troubleshooting

- **Server-version detection fails** (Keycloak 26.4+ can block
  `/admin/serverinfo`): add `keycloak_version = "26.8.4"` to `providers.tf`.
- **Gateway unreachable from your machine**: the plan §6.2 fallback is an
  in-cluster Job (`ghcr.io/opentofu/opentofu`) against
  `kc-infra-service.keycloak-system.svc:8080`.
