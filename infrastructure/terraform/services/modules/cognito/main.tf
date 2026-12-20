locals {
  default_auth_flows = [
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
    "ALLOW_USER_SRP_AUTH",
    "ALLOW_USER_AUTH",
  ]
}

resource "aws_cognito_user_pool" "pool" {
  name           = var.user_pool_name
  user_pool_tier = "ESSENTIALS"

  auto_verified_attributes = ["email"]
  username_attributes      = ["email"]
  # Accounts with TOTP enabled are challenged on every sign-in; the ahara-auth
  # pool trigger refuses tokens to accounts with internal access until they
  # enroll.
  mfa_configuration = "OPTIONAL"

  password_policy {
    minimum_length    = 8
    require_lowercase = true
    require_numbers   = true
    require_symbols   = false
    require_uppercase = true
  }

  email_configuration {
    email_sending_account = "DEVELOPER"
    source_arn            = var.ses_source_arn
    from_email_address    = var.from_email_address
  }

  sign_in_policy {
    allowed_first_auth_factors = ["PASSWORD", "WEB_AUTHN"]
  }

  web_authn_configuration {
    relying_party_id  = var.domain_name
    user_verification = "required"
  }

  dynamic "lambda_config" {
    for_each = var.pre_auth_lambda_arn != "" ? [1] : []
    content {
      # Managed signup omits optional email. The shared trigger confirms
      # eligible username-only signups. Email verification stays with Cognito.
      pre_sign_up        = var.pre_auth_lambda_arn
      pre_authentication = var.pre_auth_lambda_arn

      # V2_0 lets the trigger add access-token claims (ahara_apps).
      pre_token_generation_config {
        lambda_arn     = var.pre_auth_lambda_arn
        lambda_version = var.pre_token_version
      }
    }
  }

  software_token_mfa_configuration {
    enabled = true
  }

  lifecycle {
    # The compatibility script owns this whole block until hashicorp/aws
    # supports FactorConfiguration (hashicorp/terraform-provider-aws#47598).
    ignore_changes = [web_authn_configuration]
  }
}

resource "terraform_data" "passkey_mfa" {
  triggers_replace = {
    pool_id          = aws_cognito_user_pool.pool.id
    relying_party_id = var.domain_name
    script_sha256    = filesha256("${path.module}/set-passkey-mfa.sh")
  }

  provisioner "local-exec" {
    command = "bash \"$COGNITO_PASSKEY_SCRIPT\" \"$COGNITO_POOL_ID\" \"$COGNITO_RP_ID\""
    environment = {
      COGNITO_PASSKEY_SCRIPT = "${path.module}/set-passkey-mfa.sh"
      COGNITO_POOL_ID        = self.triggers_replace.pool_id
      COGNITO_RP_ID          = self.triggers_replace.relying_party_id
    }
  }
}

resource "aws_acm_certificate" "domain" {
  domain_name       = var.domain_name
  validation_method = "DNS"
}

resource "aws_route53_record" "cert_validation" {
  for_each = toset([var.domain_name])

  zone_id = var.domain_zone_id
  name = one([
    for dvo in aws_acm_certificate.domain.domain_validation_options : dvo.resource_record_name
    if dvo.domain_name == each.value
  ])
  type = one([
    for dvo in aws_acm_certificate.domain.domain_validation_options : dvo.resource_record_type
    if dvo.domain_name == each.value
  ])
  ttl = 300
  records = [one([
    for dvo in aws_acm_certificate.domain.domain_validation_options : dvo.resource_record_value
    if dvo.domain_name == each.value
  ])]
}

resource "aws_acm_certificate_validation" "domain" {
  certificate_arn         = aws_acm_certificate.domain.arn
  validation_record_fqdns = [for record in aws_route53_record.cert_validation : record.fqdn]
}

resource "terraform_data" "clear_stale_domain_cname" {
  triggers_replace = {
    pool_id       = aws_cognito_user_pool.pool.id
    domain_name   = var.domain_name
    zone_id       = var.domain_zone_id
    script_sha256 = filesha256("${path.module}/clear-stale-domain-cname.sh")
  }

  provisioner "local-exec" {
    command = "bash \"$CLEAR_CNAME_SCRIPT\" \"$COGNITO_POOL_ID\" \"$COGNITO_DOMAIN\" \"$ROUTE53_ZONE_ID\""
    environment = {
      CLEAR_CNAME_SCRIPT = "${path.module}/clear-stale-domain-cname.sh"
      COGNITO_POOL_ID    = self.triggers_replace.pool_id
      COGNITO_DOMAIN     = self.triggers_replace.domain_name
      ROUTE53_ZONE_ID    = self.triggers_replace.zone_id
    }
  }
}

resource "aws_cognito_user_pool_domain" "domain" {
  domain                = var.domain_name
  user_pool_id          = aws_cognito_user_pool.pool.id
  certificate_arn       = aws_acm_certificate.domain.arn
  managed_login_version = var.managed_login_version

  depends_on = [
    aws_acm_certificate_validation.domain,
    terraform_data.clear_stale_domain_cname,
  ]
}

resource "aws_route53_record" "domain" {
  zone_id         = var.domain_zone_id
  name            = var.domain_name
  type            = "CNAME"
  ttl             = 300
  records         = [aws_cognito_user_pool_domain.domain.cloudfront_distribution]
  allow_overwrite = true
}

resource "aws_cognito_user_pool_client" "clients" {
  for_each     = var.clients
  name         = each.value
  user_pool_id = aws_cognito_user_pool.pool.id

  generate_secret     = false
  explicit_auth_flows = local.default_auth_flows

  supported_identity_providers = ["COGNITO"]

  # Clients with callback URLs sign in on the managed login pages (code + PKCE).
  allowed_oauth_flows_user_pool_client = contains(keys(var.client_callback_urls), each.key)
  allowed_oauth_flows                  = contains(keys(var.client_callback_urls), each.key) ? ["code"] : null
  allowed_oauth_scopes                 = contains(keys(var.client_callback_urls), each.key) ? ["openid", "email", "profile"] : null
  callback_urls                        = lookup(var.client_callback_urls, each.key, null)
  logout_urls                          = lookup(var.client_callback_urls, each.key, null)
}
