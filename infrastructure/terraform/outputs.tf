# Passthrough outputs from layer modules for convenience from `terraform output`.

output "vpc_id" {
  value = module.network.vpc_id
}

output "alb_dns_name" {
  value = module.network.alb_dns_name
}

output "cognito_user_pool_id" {
  value = module.services.cognito_user_pool_id
}

output "rum_identity_pool_id" {
  value = module.services.rum_identity_pool_id
}

output "rum_guest_role_arn" {
  value = module.services.rum_guest_role_arn
}

output "cognito_chris_password" {
  value     = module.services.cognito_chris_password
  sensitive = true
}

output "rds_endpoint" {
  value = module.services.rds_endpoint
}

output "nas_migration_instance_id" {
  value = module.network.nas_migration_instance_id
}

output "nas_migration_private_ip" {
  value = module.network.nas_migration_private_ip
}

output "nas_migration_backup_bucket" {
  value = module.network.nas_migration_backup_bucket
}
