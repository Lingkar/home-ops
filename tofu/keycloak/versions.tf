terraform {
  required_version = "~> 1.13"

  required_providers {
    keycloak = {
      source  = "keycloak/keycloak"
      version = "~> 5.12"
    }
    # Client secret generation for confidential OIDC clients
    # (tofu/modules/oidc-client). Keycloak never reveals a secret after
    # creation, so tofu generates and holds it.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }

  # State backend: self-hosted Garage (S3-compatible), exposed at
  # s3.buijnsters.com by the internal-Gateway HTTPRoute in
  # kubernetes/infra/garage/_base/httproute.yaml.
  #
  # Two Garage constraints shape this block (see README.md):
  #   - Garage has no conditional writes (If-None-Match), so S3-native locking
  #     (use_lockfile) cannot work; locking is disabled. Single-operator risk
  #     accepted — tofu is run manually from a workstation.
  #   - Garage has no object versioning, so there is no state rollback net.
  #
  # region must match Garage's [s3_api] s3_region ("garage"). Path-style is
  # required (no wildcard DNS for *.s3.buijnsters.com). Credentials come from
  # AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY (a Garage key scoped to this
  # bucket) — never committed.
  backend "s3" {
    bucket = "tofu-state"
    key    = "keycloak/terraform.tfstate"
    region = "garage"

    endpoints = {
      s3 = "https://s3.buijnsters.com"
    }

    use_path_style              = true
    use_lockfile                = false
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_s3_checksum            = true
  }
}
