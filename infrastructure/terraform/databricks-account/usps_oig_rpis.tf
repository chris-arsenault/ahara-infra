# Deployment identity for the USPS OIG performance intelligence demonstration (Excella).
# Only this login lives here. The project's own repo defines everything it deploys, and
# the login has no access to other projects' catalogs.
resource "databricks_service_principal" "rpis" {
  display_name = "USPS OIG RPIS deployer"
}

resource "databricks_mws_permission_assignment" "rpis" {
  workspace_id = local.workspace_id
  principal_id = databricks_service_principal.rpis.id
  permissions  = ["USER"]
}

# Creating a SQL warehouse needs the cluster-create entitlement.
resource "databricks_entitlements" "rpis" {
  provider              = databricks.workspace
  service_principal_id  = databricks_service_principal.rpis.id
  workspace_access      = true
  databricks_sql_access = true
  allow_cluster_create  = true

  depends_on = [databricks_mws_permission_assignment.hub, databricks_mws_permission_assignment.rpis]
}

# The workspace's default catalog already has managed storage. The project creates and owns
# its schemas there.
resource "databricks_grant" "rpis_catalog" {
  provider   = databricks.workspace
  catalog    = "workspace"
  principal  = databricks_service_principal.rpis.application_id
  privileges = ["USE_CATALOG", "CREATE_SCHEMA"]

  depends_on = [databricks_group_member.metastore_admins_hub, databricks_mws_permission_assignment.rpis]
}

# Used from the developer's terminal through the credential broker.
resource "databricks_service_principal_secret" "rpis" {
  service_principal_id = databricks_service_principal.rpis.id
}

resource "aws_ssm_parameter" "rpis_client_id" {
  provider = aws.ahara
  name     = "/ahara/usps-oig-rpis/databricks/client-id"
  type     = "String"
  value    = databricks_service_principal.rpis.application_id
}

resource "aws_ssm_parameter" "rpis_client_secret" {
  provider         = aws.ahara
  name             = "/ahara/usps-oig-rpis/databricks/client-secret"
  type             = "SecureString"
  value_wo         = databricks_service_principal_secret.rpis.secret
  value_wo_version = 1
}
