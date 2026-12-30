# Everything the Keycloak operator's CRDs cannot yet declare (plan §5 Phase 2).
# OIDC *clients* (harbor, forgejo, …) are owned by Flux KeycloakOIDCClient CRs —
# never manage a client here. One owner per object.
#
# ORDERING: realm default scopes are NOT retroactive. Apply this module BEFORE
# any KeycloakOIDCClient CR exists, so clients created afterwards inherit the
# `groups` scope as a default at creation time.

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

# Realm-level default scopes → inherited by clients created AFTER this apply.
# Built-ins are listed explicitly: an unlisted assignment is removed on
# reconcile, so omitting e.g. "web-origins" would strip it from the realm.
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
  optional_scopes = []

  lifecycle {
    prevent_destroy = true
  }
}
