# =============================================================================
# frontier-arcana deployer role
#
# Small shared web pages at frontierarcana.com with a rate-limited Claude proxy
# for guests. Page repositories do not use this role: they assume
# frontier-arcana-publish, which the frontier-arcana repo owns and which can only
# write page folders.
# =============================================================================

module "project_frontier_arcana" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["frontier-arcana"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "frontier-arcana"
  state_key_prefix = "projects/frontier-arcana"

  module_bundles = ["website"]

  policy_modules = [
    "terraform-state",
    "dynamodb",
    "cognito-identity-pool",
  ]
}
