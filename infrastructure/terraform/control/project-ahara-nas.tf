# =============================================================================
# ahara-nas deployer role
#
# The ahara-nas repo is the Supermicro NixOS NAS & K3s appliance (deployed
# pull-based from its `release` branch, matching ahara-collector and
# ahara-vpn). CI validates the flake/VM tests and advances `release`.
# =============================================================================

module "project_ahara_nas" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["ahara-nas"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "ahara-nas"
  state_key_prefix = "projects/ahara-nas"

  policy_modules = [
    "terraform-state",
  ]
}
