output "user_pool_id" {
  description = "Cognito user pool ID"
  value       = aws_cognito_user_pool.pool.id
}

output "user_pool_arn" {
  description = "Cognito user pool ARN"
  value       = aws_cognito_user_pool.pool.arn
}

output "domain_name" {
  description = "Cognito custom domain (references the actual user pool domain resource so consumers inherit the implicit dependency)"
  value       = aws_cognito_user_pool_domain.domain.domain
}
