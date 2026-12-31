# Secrets for consumers that live outside tofu state. Both are sensitive, so
# they stay out of plan output; read them deliberately:
#
#   bash scripts/keycloak-tofu.sh output -raw harbor_client_secret
#   bash scripts/keycloak-tofu.sh output -raw forgejo_client_secret
#
# Handoff procedure (sops for forgejo, Harbor UI for harbor): docs/keycloak.md.

output "harbor_client_secret" {
  description = "Secret of the harbor client — enter it in Harbor's OIDC configuration (click-ops)."
  value       = module.harbor_client.client_secret
  sensitive   = true
}

output "forgejo_client_secret" {
  description = "Secret of the forgejo client — copy into kubernetes/apps/forgejo/_base/forgejo-oidc.sops.yaml."
  value       = module.forgejo_client.client_secret
  sensitive   = true
}
