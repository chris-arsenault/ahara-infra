module "project_yarnomancer" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["yarnomancy"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "yarnomancer"
  state_key_prefix = "projects/yarnomancer"

  module_bundles = ["website", "alb-api", "edge"]

  policy_modules = [
    "terraform-state",
    "db-migrate",
    "s3-private-storage",
  ]
}
