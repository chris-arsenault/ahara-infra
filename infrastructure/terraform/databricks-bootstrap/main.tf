terraform {
  required_version = ">= 1.14"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.44"
    }
    databricks = {
      source  = "databricks/databricks"
      version = "~> 1.146.0"
    }
  }

  backend "s3" {
    region       = "us-east-1"
    key          = "ahara/databricks-bootstrap.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = ["559098897826"]
}

# Use the Databricks account-admin profile selected by the caller.
provider "databricks" {
  host = "https://accounts.cloud.databricks.com"
}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_outbound_web_identity_federation" "ahara" {}

resource "aws_iam_role" "databricks_deployer" {
  name = "ahara-databricks-deployer"
  path = "/ahara/"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = data.aws_iam_openid_connect_provider.github.arn }
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        StringLike = {
          "token.actions.githubusercontent.com:sub" = [
            "repo:chris-arsenault/ahara-infra:ref:refs/heads/main",
            "repo:chris-arsenault@*/ahara-infra@*:ref:refs/heads/main",
          ]
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "databricks_token" {
  name = "databricks-web-identity-token"
  role = aws_iam_role.databricks_deployer.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sts:GetWebIdentityToken"
      Resource = "*"
      Condition = {
        "ForAllValues:StringEquals" = { "sts:IdentityTokenAudience" = "databricks" }
        NumericLessThanEquals       = { "sts:DurationSeconds" = 300 }
      }
    }]
  })
}

resource "databricks_service_principal" "ahara_deployer" {
  display_name = "Ahara Infrastructure Deployer"
}

resource "databricks_service_principal_federation_policy" "ahara" {
  service_principal_id = databricks_service_principal.ahara_deployer.id

  oidc_policy = {
    issuer    = aws_iam_outbound_web_identity_federation.ahara.issuer_identifier
    audiences = ["databricks"]
    subject   = aws_iam_role.databricks_deployer.arn
  }
}

resource "databricks_service_principal_role" "account_admin" {
  service_principal_id = databricks_service_principal.ahara_deployer.id
  role                 = "account_admin"

  depends_on = [databricks_service_principal_federation_policy.ahara]
}

output "aws_role_arn" {
  value = aws_iam_role.databricks_deployer.arn
}

output "databricks_client_id" {
  value = databricks_service_principal.ahara_deployer.application_id
}
