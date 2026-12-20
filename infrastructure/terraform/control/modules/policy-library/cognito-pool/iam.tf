data "aws_iam_policy_document" "this" {
  statement {
    sid    = "CognitoUserPoolAdmin"
    effect = "Allow"
    actions = [
      "cognito-idp:CreateUserPool",
      "cognito-idp:DeleteUserPool",
      "cognito-idp:UpdateUserPool",
      "cognito-idp:DescribeUserPool",
      "cognito-idp:GetUserPoolMfaConfig",
      # Terraform changes mfa_configuration through this call, not UpdateUserPool.
      "cognito-idp:SetUserPoolMfaConfig",
      "cognito-idp:ListUserPoolClients",
      "cognito-idp:AdminCreateUser",
      "cognito-idp:AdminDeleteUser",
      "cognito-idp:AdminGetUser",
      "cognito-idp:AdminSetUserPassword",
      "cognito-idp:AdminAddUserToGroup",
      "cognito-idp:AdminRemoveUserFromGroup",
      "cognito-idp:CreateGroup",
      "cognito-idp:DeleteGroup",
      "cognito-idp:GetGroup",
      "cognito-idp:UpdateGroup",
      "cognito-idp:CreateResourceServer",
      "cognito-idp:DeleteResourceServer",
      "cognito-idp:DescribeResourceServer",
      "cognito-idp:UpdateResourceServer",
      "cognito-idp:CreateManagedLoginBranding",
      "cognito-idp:DescribeManagedLoginBranding",
      "cognito-idp:DescribeManagedLoginBrandingByClient",
      "cognito-idp:UpdateManagedLoginBranding",
      "cognito-idp:DeleteManagedLoginBranding",
      "cognito-idp:TagResource",
      "cognito-idp:UntagResource"
    ]
    resources = ["arn:aws:cognito-idp:*:${var.account_id}:userpool/*"]
  }

  # Domain operations require wildcard because the domain resource is not part of the userpool ARN.
  statement {
    sid    = "CognitoUserPoolDomains"
    effect = "Allow"
    actions = [
      "cognito-idp:CreateUserPoolDomain",
      "cognito-idp:DeleteUserPoolDomain",
      "cognito-idp:DescribeUserPoolDomain",
      "cognito-idp:UpdateUserPoolDomain",
    ]
    resources = ["*"]
  }

  # Cognito creates a service-linked role when sending emails through SES (DEVELOPER mode).
  statement {
    sid       = "CreateCognitoEmailServiceLinkedRole"
    effect    = "Allow"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::${var.account_id}:role/aws-service-role/*"]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["email.cognito-idp.amazonaws.com", "cognito-idp.amazonaws.com"]
    }
  }
}
