module "project_presswright" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["presswright"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "presswright"
  state_key_prefix = "projects/presswright"

  module_bundles = ["website", "alb-api", "edge", "lambda"]

  policy_modules = [
    "terraform-state",
    "db-migrate",
    "s3-private-storage",
  ]
}
