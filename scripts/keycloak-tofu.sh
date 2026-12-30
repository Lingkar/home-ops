#!/usr/bin/env bash
set -Eeuo pipefail

# Run OpenTofu for the Keycloak realm (tofu/keycloak) with both credential
# sets wired up, so callers never export secrets by hand:
#
#   - Garage S3 state creds (AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY) from
#     the gitignored .private/garage-tofu.env. It lives in the *main* checkout;
#     worktrees reach it through the shared git common dir.
#   - Keycloak client creds (KEYCLOAK_CLIENT_ID / KEYCLOAK_CLIENT_SECRET) from
#     the in-cluster Secret kc-infra-admin (keycloak-system).
#
# Usage: keycloak-tofu.sh <tofu args...>   e.g.  keycloak-tofu.sh plan

ROOT="$(git rev-parse --show-toplevel)"
cd "$ROOT/tofu/keycloak"

# KUBECONFIG: keep what the task/mise env provides; otherwise resolve the
# sibling secrets dir (valid from the main checkout and from worktrees alike).
: "${KUBECONFIG:=$ROOT/../home-ops-secrets/kubeconfig}"
export KUBECONFIG

# Garage S3 creds live in .private/ (gitignored) of the main checkout.
COMMON="$(git rev-parse --git-common-dir)"
case "$COMMON" in
  /*) ;;
  *) COMMON="$PWD/$COMMON" ;;
esac
CREDS="$(dirname "$COMMON")/.private/garage-tofu.env"
if [[ ! -f "$CREDS" ]]; then
  echo "error: Garage S3 creds not found at $CREDS" >&2
  echo "       create it with AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY" >&2
  echo "       (see tofu/keycloak/README.md)." >&2
  exit 1
fi
set -a
# shellcheck source=/dev/null
source "$CREDS"
set +a

# Keycloak client creds from the cluster. client-id is not secret; the secret
# is 64 bytes and is only ever exported, never echoed.
export KEYCLOAK_CLIENT_ID="$(kubectl -n keycloak-system get secret kc-infra-admin -o jsonpath='{.data.client-id}' | base64 -d)"
export KEYCLOAK_CLIENT_SECRET="$(kubectl -n keycloak-system get secret kc-infra-admin -o jsonpath='{.data.client-secret}' | base64 -d)"

# Make sure the S3 backend + providers are initialized, then run the command.
tofu init -input=false >/dev/null
exec tofu "$@"
