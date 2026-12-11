# Associating the ahara-auth key swapper (Lambda@Edge) with a product's
# CloudFront distribution needs read and replication rights on that one
# function, which belongs to ahara-auth rather than the product's prefix.
data "aws_iam_policy_document" "this" {
  statement {
    sid    = "AssociateEdgeSwapper"
    effect = "Allow"
    actions = [
      "lambda:GetFunction",
      "lambda:EnableReplication*",
      "lambda:DisableReplication*",
    ]
    resources = [
      "arn:aws:lambda:us-east-1:${var.account_id}:function:ahara-auth-edge-swapper",
      "arn:aws:lambda:us-east-1:${var.account_id}:function:ahara-auth-edge-swapper:*",
    ]
  }

  statement {
    sid       = "EdgeServiceLinkedRoles"
    effect    = "Allow"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["replicator.lambda.amazonaws.com", "logger.cloudfront.amazonaws.com"]
    }
  }
}
