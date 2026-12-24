module "project_yarnomancy" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["yarnomancy"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "yarnomancy"
  state_key_prefix = "projects/yarnomancy"

  module_bundles = ["website", "alb-api", "edge"]

  policy_modules = [
    "terraform-state",
    "db-migrate",
    "s3-private-storage",
  ]
}
