# Ahara has retired Auth0: every product signs in through the shared Cognito pool (identity.tf).
# These blocks drop the tenant's settings, sign-in domain, account connection and Action from
# state without calling Auth0; the tenant and everything in it is deleted by hand. The provider
# stays configured for this one apply because state still records these resource types.

terraform {
  required_providers {
    auth0 = {
      source  = "auth0/auth0"
      version = "1.59.0"
    }
  }
}

data "aws_ssm_parameter" "auth0_domain" {
  name = "${local.ssm_prefix}/auth0/domain"
}

data "aws_ssm_parameter" "auth0_client_id" {
  name = "${local.ssm_prefix}/auth0/client-id"
}

data "aws_ssm_parameter" "auth0_client_secret" {
  name = "${local.ssm_prefix}/auth0/client-secret"
}

provider "auth0" {
  domain        = nonsensitive(data.aws_ssm_parameter.auth0_domain.value)
  client_id     = nonsensitive(data.aws_ssm_parameter.auth0_client_id.value)
  client_secret = data.aws_ssm_parameter.auth0_client_secret.value
}

removed {
  from = auth0_tenant.ahara
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_prompt.ahara
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_email_provider.ses
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_email_template.code
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_custom_domain.ahara
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_custom_domain_verification.ahara
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_connection.accounts
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_action.require_activation
  lifecycle {
    destroy = false
  }
}

removed {
  from = auth0_trigger_action.require_activation
  lifecycle {
    destroy = false
  }
}
