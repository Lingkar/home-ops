variable "realm_id" {
  description = "Realm to create the client in — pass `keycloak_realm.<name>.id`."
  type        = string
}

variable "client_id" {
  description = "Client ID: the `client_id` the app presents and the `clientId` claim in tokens."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9._-]*$", var.client_id))
    error_message = "client_id must start with a lowercase letter or digit and contain only [a-z0-9._-]."
  }
}

variable "name" {
  description = "Human-readable name shown in the Keycloak console."
  type        = string
}

variable "description" {
  description = "Free-form description. Convention: state the owning repo so console readers know where the truth lives."
  type        = string
  default     = ""
}

variable "redirect_uris" {
  description = <<-EOT
    Valid redirect URIs. Exact-match is the security norm (RFC 9700 BCP);
    wildcards are a deliberate exception (Harbor registers one callback path
    per integration and uses `/*`).
  EOT
  type        = list(string)
  default     = []
}

variable "confidential" {
  description = <<-EOT
    true: confidential client — the module generates a secret (random_password,
    held in state) and exposes it via the `client_secret` output.
    false: public client (browser CLIs, SPAs) — no secret exists; enforce PKCE
    via `pkce_code_challenge_method` instead.
  EOT
  type        = bool
  default     = true
}

variable "standard_flow_enabled" {
  description = "Authorization Code flow. True for interactive login clients."
  type        = bool
  default     = true
}

variable "pkce_code_challenge_method" {
  description = "Enforce PKCE: \"S256\" (recommended) or \"plain\". Null keeps the server default (PKCE optional)."
  type        = string
  default     = null

  validation {
    condition     = var.pkce_code_challenge_method == null || contains(["plain", "S256"], var.pkce_code_challenge_method)
    error_message = "pkce_code_challenge_method must be \"plain\", \"S256\" or null."
  }
}

variable "extra_config" {
  description = <<-EOT
    Raw client attributes, for the few settings with no first-class argument.
    Empty in normal use; the expected future use is federated-jwt workload
    identity ("jwt.credential.issuer" + "jwt.credential.sub") once the
    operator/Admin API v2 can express it (keycloak/keycloak#55712).
  EOT
  type        = map(string)
  default     = {}
}
