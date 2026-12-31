output "client_id" {
  description = "The client ID (same as the input, for convenient references)."
  value       = keycloak_openid_client.this.client_id
}

output "client_secret" {
  description = <<-EOT
    Generated client secret — confidential clients only (null for public).
    Lives in tofu state; hand it to the consumer via the procedure in
    docs/keycloak.md (sops secret for in-cluster apps, console/UI for
    click-ops ones). Marked sensitive so it stays out of plan output.
  EOT
  value       = var.confidential ? random_password.client_secret[0].result : null
  sensitive   = true
}
