# =============================================================================
# Client map: Cognito client ID to app key, read by the ahara-auth pool trigger
# (ahara-auth infrastructure/terraform/pool-trigger.tf).
# =============================================================================

# Shared trust policy for this layer's Lambda roles.
data "aws_iam_policy_document" "auth_trigger_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

# Consumer projects publish their Cognito client ID to
# /ahara/auth-trigger/clients/<name>. This is an external cross-repo contract
# (written by each consumer's terraform, read here). Allowed per the
# "internal SSM reads = drift, external cross-repo contracts = OK" policy.
data "aws_ssm_parameters_by_path" "auth_trigger_clients" {
  path            = "${local.ssm_prefix}/auth-trigger/clients"
  with_decryption = false
}

locals {
  # NOTE: replace() treats a pattern that starts AND ends with "/" as a
  # regex — the outer slashes become delimiters, so the leading + trailing
  # path slashes stay behind and every consumer name ends up prefixed with
  # "//". Use basename() instead; it returns just the last path component.
  external_client_map = {
    for i, name in data.aws_ssm_parameters_by_path.auth_trigger_clients.names :
    data.aws_ssm_parameters_by_path.auth_trigger_clients.values[i] =>
    basename(name)
  }
}

resource "aws_ssm_parameter" "auth_client_map" {
  name = "${local.ssm_prefix}/auth-trigger/client-map"
  type = "String"
  value = jsonencode(merge(
    { for key, id in module.cognito.client_ids : id => key },
    { (aws_cognito_user_pool_client.grafana.id) = "grafana" },
    local.external_client_map
  ))
}
