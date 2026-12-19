module "project_voltaflora" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["voltaflora"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "voltaflora"
  state_key_prefix = "projects/voltaflora"

  module_bundles = ["website", "alb-api", "edge", "cognito-app"]

  policy_modules = [
    "terraform-state",
    "db-migrate",
    "ssm-write",
  ]

  ssm_additional_parameter_paths = ["ahara/auth-trigger/clients/voltaflora"]
}
