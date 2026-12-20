# =============================================================================
# ahara-auth deployer role
#
# ahara-auth owns identity behavior on the shared pool: the Cognito triggers,
# app access data, API keys, the key token endpoint, the CloudFront key swapper
# and the account app. The pool itself, its domain and the ALB stay here.
# =============================================================================

module "project_ahara_auth" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["ahara-auth"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "ahara-auth"
  state_key_prefix = "projects/ahara-auth"

  module_bundles = ["website", "alb-api", "lambda", "cognito-app"]

  # The account app publishes its client ID to the auth-trigger client map
  # contract, like every other app on the pool.
  ssm_additional_parameter_paths = ["ahara/auth-trigger/clients/account"]

  policy_modules = [
    "terraform-state",
    "dynamodb",
    "kms-admin",
    "ssm-write",
    "cloudwatch-alarms",
  ]
}

# Lambda@Edge: the key swapper is replicated to CloudFront edge locations.
# CloudFront needs replication rights on the function and the two
# service-linked roles that Lambda@Edge uses.
resource "aws_iam_role_policy" "ahara_auth_lambda_edge" {
  name = "ahara-auth-lambda-edge"
  role = module.project_ahara_auth.role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReplicateEdgeFunctions"
        Effect = "Allow"
        Action = [
          "lambda:EnableReplication*",
          "lambda:DisableReplication*",
        ]
        Resource = [
          "arn:aws:lambda:us-east-1:${local.account_id}:function:ahara-auth-*",
          "arn:aws:lambda:us-east-1:${local.account_id}:function:ahara-auth-*:*",
        ]
      },
      {
        Sid      = "EdgeServiceLinkedRoles"
        Effect   = "Allow"
        Action   = ["iam:CreateServiceLinkedRole"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "iam:AWSServiceName" = [
              "replicator.lambda.amazonaws.com",
              "logger.cloudfront.amazonaws.com",
            ]
          }
        }
      },
    ]
  })
}

# Chat-agent sign-in and federated identity providers on the shared pool:
# ahara-auth owns the shared CIMD policy (through the awscc provider, which
# calls Cloud Control), one resource server per product (binding the product
# URL into aud), and social/OIDC identity providers (Google, GitHub). These
# actions cannot change the pool's settings, triggers or MFA.
resource "aws_iam_role_policy" "ahara_auth_agent_sign_in" {
  name = "ahara-auth-agent-sign-in"
  role = module.project_ahara_auth.role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CimdPoliciesAndResourceServers"
        Effect = "Allow"
        Action = [
          "cognito-idp:CreateCIMDPolicy",
          "cognito-idp:DescribeCIMDPolicy",
          "cognito-idp:UpdateCIMDPolicy",
          "cognito-idp:DeleteCIMDPolicy",
          "cognito-idp:ListCIMDPolicies",
          "cognito-idp:ListClientMetadataURLs",
          "cognito-idp:UpdateClientMetadataURLState",
          "cognito-idp:CreateResourceServer",
          "cognito-idp:DescribeResourceServer",
          "cognito-idp:UpdateResourceServer",
          "cognito-idp:DeleteResourceServer",
          "cognito-idp:ListResourceServers",
          "cognito-idp:CreateIdentityProvider",
          "cognito-idp:DescribeIdentityProvider",
          "cognito-idp:UpdateIdentityProvider",
          "cognito-idp:DeleteIdentityProvider",
          "cognito-idp:ListIdentityProviders",
          "cognito-idp:CreateManagedLoginBranding",
          "cognito-idp:DescribeManagedLoginBranding",
          "cognito-idp:DescribeManagedLoginBrandingByClient",
          "cognito-idp:UpdateManagedLoginBranding",
          "cognito-idp:DeleteManagedLoginBranding",
        ]
        Resource = "arn:aws:cognito-idp:us-east-1:${local.account_id}:userpool/*"
      },
      {
        Sid    = "CloudControlForAwscc"
        Effect = "Allow"
        Action = [
          "cloudformation:CreateResource",
          "cloudformation:GetResource",
          "cloudformation:UpdateResource",
          "cloudformation:DeleteResource",
          "cloudformation:GetResourceRequestStatus",
          "cloudformation:ListResources",
        ]
        Resource = "*"
      },
    ]
  })
}

# Scratch user pools for spikes and tests. Scoped by the Project tag so this
# role can create and delete its own pools but cannot change the shared pool,
# which carries Project = ahara.
resource "aws_iam_role_policy" "ahara_auth_scratch_pools" {
  name = "ahara-auth-scratch-pools"
  role = module.project_ahara_auth.role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "CreateTaggedPools"
        Effect   = "Allow"
        Action   = ["cognito-idp:CreateUserPool", "cognito-idp:TagResource"]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "ahara-auth" }
        }
      },
      {
        # Domain actions also authorize against the userpool resource, so the
        # tag condition keeps them off the shared pool's domain.
        Sid      = "ManageOwnPools"
        Effect   = "Allow"
        Action   = ["cognito-idp:*"]
        Resource = "arn:aws:cognito-idp:us-east-1:${local.account_id}:userpool/*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "ahara-auth" }
        }
      },
    ]
  })
}
