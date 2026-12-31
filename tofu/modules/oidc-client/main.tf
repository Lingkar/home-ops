# One OIDC client on a realm.
#
# Secret model (the tofu pivot's core decision): Keycloak never reveals a
# client secret after creation, and the operator's CRDs cannot configure
# federated-jwt clients yet (keycloak/keycloak#55712), so confidential
# clients get their secret generated HERE — random_password, held in tofu
# state — and handed to consumers via the `client_secret` output. Rotation =
# replace the password resource (e.g. `tofu taint`); every consumer must be
# updated in the same change (docs/keycloak.md carries the handoff steps).
#
# Deliberately NOT exposed (the dangerous surface, per client-management
# research): full_scope_allowed, service_accounts_enabled, protocol mappers,
# role mappings, token lifespans. Those stay realm-level (tofu/keycloak) or
# console click-ops.

resource "random_password" "client_secret" {
  count = var.confidential ? 1 : 0

  length  = 64
  special = false
}

resource "keycloak_openid_client" "this" {
  realm_id    = var.realm_id
  client_id   = var.client_id
  name        = var.name
  description = var.description

  enabled = true

  access_type = var.confidential ? "CONFIDENTIAL" : "PUBLIC"

  standard_flow_enabled       = var.standard_flow_enabled
  direct_access_grants_enabled = false # no homelab client wants the ROPC grant

  valid_redirect_uris = var.redirect_uris

  client_secret = var.confidential ? random_password.client_secret[0].result : null

  pkce_code_challenge_method = var.pkce_code_challenge_method

  extra_config = var.extra_config
}
