# Reader site and API. The Databricks lakehouse has its own role in databricks-account.
module "project_sutra_orbis_mana" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["sutra-orbis-mana"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "sutra"
  state_key_prefix = "projects/sutra-orbis-mana"

  module_bundles = ["website", "alb-api", "cognito-app"]

  policy_modules = ["terraform-state"]
}
