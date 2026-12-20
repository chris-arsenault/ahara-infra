# =============================================================================
# Cognito User Pool (shared across all ahara apps)
#
# Auth domain: auth.services.ahara.io. Putting Cognito on a subdomain of services.ahara.io means its parent-
# domain DNS requirement is satisfied by services/dns.tf without touching
# the apex zone (ahara.io), which is owned by ahara-portal.
# =============================================================================

# Cross-repo contract published by ahara-auth (infrastructure/terraform/pool-trigger.tf).
data "aws_ssm_parameter" "ahara_auth_pool_trigger" {
  name = "/ahara-auth/pool-trigger/arn"
}

module "cognito" {
  source = "./modules/cognito"

  user_pool_name     = coalesce(var.cognito_user_pool_name, "${local.prefix}-users")
  ses_source_arn     = "arn:aws:ses:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:identity/${var.domain_name}"
  from_email_address = "Ahara <auth@${var.domain_name}>"
  domain_name        = local.auth_domain
  domain_zone_id     = var.route53_zone_id
  clients = length(var.cognito_clients) > 0 ? var.cognito_clients : {
    svap = "svap-app"
  }
  # The trigger lives in ahara-auth.
  pre_auth_lambda_arn = nonsensitive(data.aws_ssm_parameter.ahara_auth_pool_trigger.value)
  # V2 events let the trigger add the ahara_apps access-token claim.
  pre_token_version = "V2_0"
  # Managed login: needed for chat-agent sign-in (CIMD) and passkeys.
  # Each repo owns the managed login branding for its own hosted-login clients.
  managed_login_version = 2

  # Cognito CreateUserPoolDomain verifies that the PARENT domain
  # (services.ahara.io) has an A record before it succeeds. That record
  # lives in services/dns.tf — this dep ensures it is created first.
  depends_on = [aws_route53_record.services_parent]
}

# =============================================================================
# App Authorizations Table (gates per-app access via pre-auth Lambda)
# =============================================================================

resource "aws_dynamodb_table" "app_authorizations" {
  name         = local.app_authorizations_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "username"

  attribute {
    name = "username"
    type = "S"
  }
}


# =============================================================================
# ALB Cognito Client (for authenticate-cognito action on dashboard routes)
# =============================================================================

resource "aws_cognito_user_pool_client" "alb" {
  name         = "${local.prefix}-alb"
  user_pool_id = module.cognito.user_pool_id

  generate_secret                      = true
  explicit_auth_flows                  = ["ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_AUTH"]
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  allowed_oauth_flows_user_pool_client = true
  supported_identity_providers         = ["COGNITO"]

  callback_urls = [
    "https://dashboards.${local.services_domain}/oauth2/idpresponse",
    "https://airwave.${local.services_domain}/oauth2/idpresponse"
  ]

  logout_urls = [
    "https://dashboards.${local.services_domain}/logout",
    "https://airwave.${local.services_domain}/logout"
  ]
}

resource "aws_cognito_user_pool_client" "grafana" {
  name         = "${local.prefix}-grafana"
  user_pool_id = module.cognito.user_pool_id

  generate_secret                      = true
  explicit_auth_flows                  = ["ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_AUTH"]
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  allowed_oauth_flows_user_pool_client = true
  supported_identity_providers         = ["COGNITO"]

  callback_urls = [
    "https://dashboards.${local.services_domain}/login/generic_oauth"
  ]

  logout_urls = [
    "https://dashboards.${local.services_domain}/login"
  ]
}

resource "aws_cognito_managed_login_branding" "alb" {
  user_pool_id                = module.cognito.user_pool_id
  client_id                   = aws_cognito_user_pool_client.alb.id
  use_cognito_provided_values = true
}

resource "aws_cognito_managed_login_branding" "grafana" {
  user_pool_id                = module.cognito.user_pool_id
  client_id                   = aws_cognito_user_pool_client.grafana.id
  use_cognito_provided_values = true
}
