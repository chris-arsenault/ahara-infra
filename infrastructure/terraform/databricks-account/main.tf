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
    key          = "ahara/databricks-account.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

variable "databricks_account_id" {
  type = string
}

variable "databricks_client_id" {
  type = string
}

locals {
  region             = "us-west-2"
  aws_account        = "559098897826"
  project            = "sutra-orbis-mana"
  project_bucket_arn = "arn:aws:s3:::ahara-${local.project}-${local.aws_account}"
  project_state      = "ahara/${local.project}-lakehouse.tfstate"
  state_bucket_arn   = "arn:aws:s3:::tfstate-${local.aws_account}"
  workspace_id       = 7474654086293274
  workspace_url      = "https://dbc-26ad6f82-50f2.cloud.databricks.com"
}

provider "aws" {
  region              = local.region
  allowed_account_ids = [local.aws_account]
}

provider "databricks" {
  host       = "https://accounts.cloud.databricks.com"
  account_id = var.databricks_account_id
}

provider "databricks" {
  alias = "workspace"
  host  = local.workspace_url
}

import {
  to = databricks_metastore.regional
  id = "8bf88de0-b462-4e5b-8622-8e12c25d7cd2"
}

resource "databricks_metastore" "regional" {
  name                    = "metastore_aws_us_west_2"
  region                  = local.region
  external_access_enabled = true
  owner                   = databricks_group.metastore_admins.display_name

  lifecycle {
    prevent_destroy = true
  }
}

data "databricks_service_principal" "hub" {
  application_id = var.databricks_client_id
}

# Metastore admins. The hub needs the role to grant on system schemas such as system.billing.
# Before this group, the workspace's own setup service principal (a6dc0175-..., workspace-local,
# so it cannot join an account group) owned the metastore outside Terraform.
resource "databricks_group" "metastore_admins" {
  display_name = "Ahara metastore admins"
}

resource "databricks_group_member" "metastore_admins_hub" {
  group_id  = databricks_group.metastore_admins.id
  member_id = data.databricks_service_principal.hub.id
}

# The account owner's own login.
data "databricks_user" "owner" {
  user_id = "75522810898147"
}

resource "databricks_group_member" "metastore_admins_owner" {
  group_id  = databricks_group.metastore_admins.id
  member_id = data.databricks_user.owner.id
}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_role" "sutra" {
  name = "ahara-${local.project}-databricks"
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
            "repo:chris-arsenault/${local.project}:ref:refs/heads/main",
            "repo:chris-arsenault@*/${local.project}@*:ref:refs/heads/main",
          ]
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "sutra" {
  name = "sutra-lakehouse"
  role = aws_iam_role.sutra.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "sts:GetWebIdentityToken"
        Resource = "*"
        Condition = {
          "ForAllValues:StringEquals" = { "sts:IdentityTokenAudience" = "databricks" }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation", "s3:GetBucketVersioning", "s3:ListBucket"]
        Resource = local.state_bucket_arn
      },
      {
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = [
          "${local.state_bucket_arn}/${local.project_state}",
          "${local.state_bucket_arn}/${local.project_state}.tflock",
          "${local.project_bucket_arn}/*",
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:CreateBucket", "s3:DeleteBucket", "s3:Get*", "s3:ListBucket", "s3:PutBucketPublicAccessBlock", "s3:PutBucketTagging", "s3:PutEncryptionConfiguration"]
        Resource = local.project_bucket_arn
      },
      {
        Effect = "Allow"
        Action = [
          "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:GetRolePolicy", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
          "iam:ListRolePolicies", "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole",
        ]
        Resource = "arn:aws:iam::${local.aws_account}:role/ahara-${local.project}-unity-catalog"
      },
    ]
  })
}

resource "databricks_service_principal" "sutra" {
  display_name = "Sutra Orbis Mana"
}

resource "databricks_service_principal_federation_policy" "sutra" {
  service_principal_id = databricks_service_principal.sutra.id
  oidc_policy = {
    issuer    = "https://a16ae23b-9f76-44c5-b1d2-b2fa9a1d7133.tokens.sts.global.api.aws"
    audiences = ["databricks"]
    subject   = aws_iam_role.sutra.arn
  }
}

resource "databricks_mws_permission_assignment" "sutra" {
  workspace_id = local.workspace_id
  principal_id = databricks_service_principal.sutra.id
  permissions  = ["ADMIN"]
}

resource "databricks_mws_permission_assignment" "hub" {
  workspace_id = local.workspace_id
  principal_id = data.databricks_service_principal.hub.id
  permissions  = ["ADMIN"]
}

resource "databricks_grant" "sutra" {
  provider   = databricks.workspace
  metastore  = databricks_metastore.regional.id
  principal  = databricks_service_principal.sutra.application_id
  privileges = ["CREATE_CATALOG", "CREATE_EXTERNAL_LOCATION", "CREATE_STORAGE_CREDENTIAL"]

  depends_on = [databricks_mws_permission_assignment.hub, databricks_mws_permission_assignment.sutra]
}

# Runtime identities of the Sutra Orbis Mana application. The project Terraform grants their data access.
locals {
  sutra_principals = {
    jobs       = "Sutra Orbis Mana jobs"
    evaluation = "Sutra Orbis Mana evaluation"
    reader     = "Sutra Orbis Mana reader"
    operator   = "Sutra Orbis Mana operator"
  }
  # The reader Lambda role created by the project's alb-api module (prefix "sutra").
  sutra_reader_role_arn = "arn:aws:iam::${local.aws_account}:role/sutra-lambda"
}

resource "databricks_service_principal" "sutra_runtime" {
  for_each     = local.sutra_principals
  display_name = each.value
}

resource "databricks_mws_permission_assignment" "sutra_runtime" {
  for_each     = local.sutra_principals
  workspace_id = local.workspace_id
  principal_id = databricks_service_principal.sutra_runtime[each.key].id
  permissions  = ["USER"]
}

# The project's deployer sets these identities as the run_as of the jobs it deploys.
resource "databricks_access_control_rule_set" "sutra_run_as" {
  for_each = toset(["jobs", "evaluation"])
  name     = "accounts/${var.databricks_account_id}/servicePrincipals/${databricks_service_principal.sutra_runtime[each.key].application_id}/ruleSets/default"

  grant_rules {
    principals = ["servicePrincipals/${databricks_service_principal.sutra.application_id}"]
    role       = "roles/servicePrincipal.user"
  }
}

# The reader Lambda signs in with its AWS role through outbound identity federation; no secret.
resource "databricks_service_principal_federation_policy" "sutra_reader" {
  service_principal_id = databricks_service_principal.sutra_runtime["reader"].id
  oidc_policy = {
    issuer    = "https://a16ae23b-9f76-44c5-b1d2-b2fa9a1d7133.tokens.sts.global.api.aws"
    audiences = ["databricks"]
    subject   = local.sutra_reader_role_arn
  }
}

# The operator runs jobs and reads data from the researcher's terminal with an OAuth M2M secret.
resource "databricks_service_principal_secret" "sutra_operator" {
  service_principal_id = databricks_service_principal.sutra_runtime["operator"].id
}

# Emails the account owner when the Sutra workspace's list-price spending passes $50 in a month.
# Databricks has no hard spending stop for compute; this only alerts.
resource "databricks_budget" "sutra" {
  display_name = "Sutra Orbis Mana"

  alert_configurations {
    time_period        = "MONTH"
    trigger_type       = "CUMULATIVE_SPENDING_EXCEEDED"
    quantity_type      = "LIST_PRICE_DOLLARS_USD"
    quantity_threshold = "50"

    action_configurations {
      action_type = "EMAIL_NOTIFICATION"
      target      = data.databricks_user.owner.user_name
    }
  }

  filter {
    workspace_id {
      operator = "IN"
      values   = [local.workspace_id]
    }
  }
}

# The operator reads billed usage and list prices to measure what each Sutra job run cost.
resource "databricks_grant" "sutra_operator_billing" {
  provider  = databricks.workspace
  schema    = "system.billing"
  principal = databricks_service_principal.sutra_runtime["operator"].application_id
  # System schemas are shared through Delta Sharing; they cannot be read outside Databricks.
  privileges = ["USE_SCHEMA", "SELECT"]

  depends_on = [databricks_metastore.regional, databricks_group_member.metastore_admins_hub, databricks_mws_permission_assignment.sutra_runtime]
}

provider "aws" {
  alias  = "ahara"
  region = "us-east-1"
}

resource "aws_ssm_parameter" "sutra_operator_client_id" {
  provider = aws.ahara
  name     = "/ahara/sutra-orbis-mana/databricks/operator/client-id"
  type     = "String"
  value    = databricks_service_principal.sutra_runtime["operator"].application_id
}

resource "aws_ssm_parameter" "sutra_operator_client_secret" {
  provider         = aws.ahara
  name             = "/ahara/sutra-orbis-mana/databricks/operator/client-secret"
  type             = "SecureString"
  value_wo         = databricks_service_principal_secret.sutra_operator.secret
  value_wo_version = 1
}

output "sutra" {
  value = {
    workspace_url = local.workspace_url
    aws_role_arn  = aws_iam_role.sutra.arn
    client_id     = databricks_service_principal.sutra.application_id
    runtime_client_ids = {
      for key, principal in databricks_service_principal.sutra_runtime : key => principal.application_id
  } }
}
