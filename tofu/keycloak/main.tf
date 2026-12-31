# Realm-level config the Keycloak operator's CRDs cannot declare (plan §5
# Phase 2) + the OIDC clients (Phase 3, clients.tf — they moved here from
# KeycloakOIDCClient CRs; see clients.tf for why). One owner per object.
#
# ORDERING: realm default scopes are NOT retroactive. The assignment must
# exist before clients are created so they inherit the `groups` scope as a
# default at creation time — same apply; the client modules carry the
# depends_on (clients.tf).

resource "keycloak_realm" "infra" {
  realm        = "infra"
  enabled      = true
  display_name = "Infra"
}

resource "keycloak_group" "admin" {
  realm_id = keycloak_realm.infra.id
  name     = "admin"
}

resource "keycloak_group" "dev" {
  realm_id = keycloak_realm.infra.id
  name     = "dev"
}

resource "keycloak_openid_client_scope" "groups" {
  realm_id    = keycloak_realm.infra.id
  name        = "groups"
  description = "Adds the user's group memberships to the token"
}

resource "keycloak_openid_group_membership_protocol_mapper" "groups" {
  realm_id        = keycloak_realm.infra.id
  client_scope_id = keycloak_openid_client_scope.groups.id
  name            = "group-membership"
  claim_name      = "groups" # matches Harbor's oidc_groups_claim
}

# Optional scope carrying the agentgateway LLM audience: clients that request
# it (opencode's identity does) get aud=llm.buijnsters.com on their access
# tokens, which the agentgateway jwtAuthentication provider config expects.
# Optional, not default, so harbor/forgejo tokens stay free of it.
resource "keycloak_openid_client_scope" "llm_gateway" {
  realm_id    = keycloak_realm.infra.id
  name        = "llm-gateway"
  description = "Adds the agentgateway LLM audience to the token"
}

resource "keycloak_openid_audience_protocol_mapper" "llm_gateway" {
  realm_id        = keycloak_realm.infra.id
  client_scope_id = keycloak_openid_client_scope.llm_gateway.id
  name            = "llm-gateway-audience"

  included_custom_audience = "llm.buijnsters.com"
  add_to_access_token      = true
}

# Realm-level default scopes → inherited by clients created AFTER this apply.
# Built-ins are listed explicitly: an unlisted assignment is removed on
# reconcile, so omitting e.g. "web-origins" would strip it from the realm.
# offline_access is listed explicitly too — realm-level assignments are a
# full set, and opencode needs it requestable for refresh tokens.
resource "keycloak_client_scope_assignments" "realm_defaults" {
  realm_id = keycloak_realm.infra.id

  default_scopes = [
    "profile",
    "email",
    "roles",
    "web-origins",
    "acr",
    "basic",
    keycloak_openid_client_scope.groups.name,
  ]
  optional_scopes = [
    "offline_access",
    keycloak_openid_client_scope.llm_gateway.name,
  ]

  lifecycle {
    prevent_destroy = true
  }
}
