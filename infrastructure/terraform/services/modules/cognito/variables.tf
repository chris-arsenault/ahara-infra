variable "user_pool_name" {
  description = "Name for the Cognito user pool"
  type        = string
}

variable "existing_user_pool_id" {
  description = "Published ID of the shared pool, used to configure WebAuthn MFA before updating its sign-in policy."
  type        = string
}

variable "domain_name" {
  description = "Custom domain name for Cognito (e.g., auth.example.com)"
  type        = string
}

variable "domain_zone_id" {
  description = "Route53 hosted zone id for the Cognito domain"
  type        = string
}

variable "clients" {
  description = "Map of client keys to client names"
  type        = map(string)
}

variable "client_callback_urls" {
  description = "Client keys to the URLs their managed login sign-in and sign-out return to. A client listed here gets the code flow."
  type        = map(list(string))
  default     = {}
}

variable "managed_login_version" {
  description = "Hosted sign-in pages on the domain: 1 is the classic hosted UI, 2 is managed login. CIMD (chat-agent sign-in) works only with 2, and under 2 a client without a managed login branding gets no sign-in page."
  type        = number
  default     = 1
}

variable "hosted_login_client_ids" {
  description = "IDs of the clients that use the hosted code flow; each gets a managed login branding before the domain switches to managed login."
  type        = set(string)
  default     = []
}

variable "pre_token_version" {
  description = "Pre-token-generation event version: V1_0 (ID token only) or V2_0 (access-token claims, needed for ahara_apps)."
  type        = string
  default     = "V1_0"
}

variable "pre_auth_lambda_arn" {
  description = "ARN of the Pre-Authentication Lambda trigger"
  type        = string
  default     = ""
}
