data "aws_iam_policy_document" "this" {
  statement {
    sid    = "ProjectLogGroups"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:DescribeLogGroups",
      "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource",
      "logs:ListTagsForResource",
      "logs:ListTagsLogGroup",
    ]
    resources = [
      "arn:aws:logs:*:${var.account_id}:log-group:/aws/${var.prefix}/*",
      "arn:aws:logs:*:${var.account_id}:log-group:/aws/${var.prefix}/*:*",
    ]
  }
}
