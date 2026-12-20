# =============================================================================
# Seed Users
# =============================================================================

resource "random_password" "cognito_chris" {
  length      = 16
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_cognito_user" "chris" {
  user_pool_id   = module.cognito.user_pool_id
  username       = var.seed_user_email
  password       = random_password.cognito_chris.result
  message_action = "SUPPRESS"

  attributes = {
    email          = var.seed_user_email
    email_verified = "true"
    name           = "chris"
  }

  lifecycle {
    ignore_changes = [attributes, password]
  }
}

# The owner's subject, for products that give the owner an administrator surface
# (rolling-local's /admin routes check the access token's sub against it).
resource "aws_ssm_parameter" "owner_subject" {
  name  = "/ahara/cognito/owner-subject"
  type  = "String"
  value = aws_cognito_user.chris.sub
}
