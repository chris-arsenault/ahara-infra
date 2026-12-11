# =============================================================================
# Managed login brandings
#
# Chat-agent sign-in (CIMD) works only on managed login (domain
# managed_login_version = 2). Under managed login, a client without a branding
# gets "Login pages unavailable" instead of a sign-in page (ahara-auth M1
# spike, 2026-12-11). Every client that uses the hosted code flow therefore
# gets a branding with Cognito's default style, and the domain waits for them
# (main.tf). The caller lists those clients (services/identity.tf).
# =============================================================================

resource "aws_cognito_managed_login_branding" "hosted" {
  for_each = var.hosted_login_client_ids

  user_pool_id                = aws_cognito_user_pool.pool.id
  client_id                   = each.value
  use_cognito_provided_values = true
}
