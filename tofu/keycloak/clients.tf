# OIDC clients (plan §5 Phase 3, redone as tofu after the CR pivot review).
#
# Why not the operator's KeycloakOIDCClient CRs: they cannot express PKCE
# enforcement (no attributes field), baseUrl/rootUrl, or — the blocker — the
# federated-jwt client authenticator that future secret-free workload identity
# needs (keycloak/keycloak#55712: neither the CRs nor Admin API v2 can
# configure it yet). The provider can express all of it, so clients live here
# next to the realm they belong to. Revisit the CRs when they mature; the
# migration path is add-CR → `tofu state rm` → operator adopts.
#
# Realm default scopes are NOT retroactive, and tofu creates independent
# resources in parallel — on a fresh apply a client could be POSTed before
# the scope-assignment resource lands, missing the `groups` default. The
# assignment has no natural reference into the client, so this is the one
# invariant that justifies an explicit depends_on (each client module).
# Clients added by later applies inherit automatically (the assignment is
# already live).

module "harbor_client" {
  source = "../modules/oidc-client"

  depends_on = [keycloak_client_scope_assignments.realm_defaults]

  realm_id = keycloak_realm.infra.id
  client_id = "harbor"
  name = "Harbor"
  description = "Owned by OpenTofu (home-ops). Do not edit in console."

  # Harbor's callback is /c/oidc/callback; the wildcard is deliberate (plan
  # §6.4) — Harbor registers many integrations under one client.
  redirect_uris = ["https://harbor.buijnsters.com/*"]
}

module "forgejo_client" {
  source = "../modules/oidc-client"

  depends_on = [keycloak_client_scope_assignments.realm_defaults]

  realm_id = keycloak_realm.infra.id
  client_id = "forgejo"
  name = "Forgejo"
  description = "Owned by OpenTofu (home-ops). Do not edit in console."

  # Auth source name "keycloak" fixes the callback path (docs/forgejo.md).
  redirect_uris = ["https://git.buijnsters.com/user/oauth2/keycloak/callback"]
}

module "opencode_cli_client" {
  source = "../modules/oidc-client"

  depends_on = [keycloak_client_scope_assignments.realm_defaults]

  realm_id = keycloak_realm.infra.id
  client_id = "opencode-cli"
  name = "OpenCode"
  description = "Owned by OpenTofu (home-ops). Do not edit in console."

  # Public client on purpose: opencode's native identities sign-in is
  # Authorization Code + PKCE against a loopback redirect. The old CRD could
  # not enforce S256; the provider can.
  confidential = false
  pkce_code_challenge_method = "S256"
  redirect_uris = ["http://127.0.0.1:51121/callback"]
  # Requests the optional `llm-gateway` scope (aud=llm.buijnsters.com for
  # agentgateway) + `offline_access` (refresh tokens) via its scope string —
  # both are realm-level optional scopes, no per-client assignment needed.
}
