module "project_nas_text_embeddings_inference" {
  source = "./modules/managed-project"

  oidc_provider_arn = aws_iam_openid_connect_provider.github.arn
  account_id        = local.account_id

  github_pat         = local.github_pat
  allowed_repos      = ["nas-text-embeddings-inference"]
  allowed_branches   = ["main"]
  allow_pull_request = true

  prefix           = "nas-text-embeddings-inference"
  state_key_prefix = "projects/nas-text-embeddings-inference"

  module_bundles = []

  policy_modules = [
    "terraform-state",
    "komodo-deploy",
  ]
}

# The router needs only direct regional inference. Bound the machine-role
# module's default project parameter grants out of its effective permissions.
data "aws_iam_policy_document" "nas_tei_titan" {
  statement {
    sid       = "InvokeRegionalTitanTextV2"
    actions   = ["bedrock:InvokeModel"]
    resources = ["arn:${data.aws_partition.current.partition}:bedrock:us-east-1::foundation-model/amazon.titan-embed-text-v2:0"]
  }
}

resource "aws_iam_policy" "nas_tei_router_boundary" {
  count  = local.ahara_machines_count
  name   = "pb-nas-text-embeddings-inference-router"
  policy = data.aws_iam_policy_document.nas_tei_titan.json
}

module "nas_tei_router_role" {
  count  = local.ahara_machines_count
  source = "../modules/machine-role"

  prefix                   = "nas-text-embeddings-inference"
  name                     = "router"
  policy_json              = data.aws_iam_policy_document.nas_tei_titan.json
  permissions_boundary_arn = aws_iam_policy.nas_tei_router_boundary[0].arn

  entry_role_arn               = aws_iam_role.ahara_machines_entry[0].arn
  read_entry_role_arn_from_ssm = false
}
