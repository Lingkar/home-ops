provider "keycloak" {
  url   = "https://keycloak.buijnsters.com"
  realm = "master"

  # client_id + client_secret are read from the environment:
  #   KEYCLOAK_CLIENT_ID      (= keycloak-operator, the kc-infra-admin SA client)
  #   KEYCLOAK_CLIENT_SECRET  (from Secret kc-infra-admin, keycloak-system)
  # Export them before running tofu — see README.md. Never hardcode them here.
  #
  # If `tofu plan` fails to detect the server version (Keycloak 26.4+ blocks
  # /admin/serverinfo for some service accounts), add:
  #   keycloak_version = "26.8.4"
}
