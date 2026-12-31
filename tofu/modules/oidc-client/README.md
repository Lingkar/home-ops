# oidc-client — one Keycloak OIDC client, secret included

Reusable module for the homelab's OIDC clients (instantiated in
`tofu/keycloak/clients.tf`). It covers the *safe* client surface — id, name,
redirect URIs, public-vs-confidential, PKCE — and deliberately hides the
dangerous one (full scope, service accounts, mappers, role mappings, token
lifespans): those stay realm-level or console click-ops.

## Secret model

- **Confidential** (default): the module generates a 64-char secret with
  `random_password` and exposes it via the `client_secret` output. Keycloak
  never reveals a secret after creation, so tofu *is* the source of truth and
  the secret lives in state (accepted risk; the Garage bucket is
  access-controlled and the state is never committed).
- **Public** (`confidential = false`): no secret exists. Enforce PKCE with
  `pkce_code_challenge_method = "S256"`.

Handoff to consumers after `tofu apply` (see `docs/keycloak.md`):

- in-cluster apps → copy `tofu output -raw <name>_client_secret` into the
  app's sops secret and commit;
- click-ops apps (Harbor) → enter it in the app's UI/config.

## Usage

```hcl
module "example_client" {
  source = "../modules/oidc-client"

  realm_id      = keycloak_realm.example.id
  client_id     = "example"
  name          = "Example"
  description   = "Owned by OpenTofu (home-ops). Do not edit in console."
  redirect_uris = ["https://example.${SECRET_DOMAIN}/callback"]

  # confidential = true (default)
  # pkce_code_challenge_method = "S256"
}
```

## Notes

- `direct_access_grants_enabled` is hardcoded `false` (no homelab client uses
  the password grant).
- Realm default scopes are **not retroactive**: clients created after
  `keycloak_client_scope_assignments.realm_defaults` inherits `groups`
  automatically; clients that existed before it do not.
- Rotation: replace the password resource (`tofu taint
  module.<name>.random_password.client_secret`), apply, then update every
  consumer in the same change window.
