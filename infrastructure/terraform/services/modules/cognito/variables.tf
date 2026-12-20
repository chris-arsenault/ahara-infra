variable "user_pool_name" {
  description = "Name for the Cognito user pool"
  type        = string
}

variable "ses_source_arn" {
  description = "Verified SES domain or email identity ARN used by Cognito to send verification and recovery emails."
  type        = string
}

variable "from_email_address" {
  description = "Sender address (e.g. Ahara <auth@ahara.io>) for Cognito SES emails."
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
