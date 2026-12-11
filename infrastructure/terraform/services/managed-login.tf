# =============================================================================
# Managed login brandings for the shared pool
#
# Chat-agent sign-in (CIMD) works only on managed login (domain
# managed_login_version = 2). Under managed login, a client without a branding
# gets "Login pages unavailable" instead of a sign-in page (ahara-auth M1
# spike, 2026-12-11). Every client that uses the hosted code flow therefore
# gets a branding with Cognito's default style. Brandings have no effect while
# the domain serves the classic hosted UI, so they land before the domain
# changes. A client created by another repository gets its branding on the
# next apply here.
# =============================================================================

data "aws_cognito_user_pool_clients" "all" {
  user_pool_id = module.cognito.user_pool_id
}

data "aws_cognito_user_pool_client" "each" {
  for_each     = toset(data.aws_cognito_user_pool_clients.all.client_ids)
  user_pool_id = module.cognito.user_pool_id
  client_id    = each.value
}

resource "aws_cognito_managed_login_branding" "hosted" {
  for_each = {
    for id, client in data.aws_cognito_user_pool_client.each : id => client
    if contains(coalesce(client.allowed_oauth_flows, []), "code")
  }

  user_pool_id                = module.cognito.user_pool_id
  client_id                   = each.key
  use_cognito_provided_values = true
}
