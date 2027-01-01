# =============================================================================
# NAS appliance machine role, encrypted backup bucket, SES alerting & heartbeat
#
# Grants spiffe://ahara/appliance/nas least-privilege access via IAM Roles
# Anywhere (zero static credentials on the NAS) to:
#   1. Store and verify age-encrypted off-host backups in a dedicated versioned,
#      SSE-KMS S3 bucket (PostgreSQL 18 dumps, sulion-broker master.key,
#      legato certs/SQLite, airwave SQLite).
#   2. Send operational alert emails via verified SES identity ahara.io from
#      alerts@ahara.io (survives K3s and Grafana outages).
#   3. Publish the 5-minute Dead Man's Switch heartbeat metric to CloudWatch
#      namespace Ahara/NAS.
# =============================================================================

resource "aws_kms_key" "ahara_nas_backups" {
  count = local.ahara_machines_count

  description             = "Wraps the NAS appliance's off-host backups in S3"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  tags = {
    Name = "ahara-nas-backups"
  }

  depends_on = [module.ahara_infra_project]
}

resource "aws_kms_alias" "ahara_nas_backups" {
  count = local.ahara_machines_count

  name          = "alias/ahara-nas-backups"
  target_key_id = aws_kms_key.ahara_nas_backups[0].key_id
}

resource "aws_s3_bucket" "ahara_nas_backups" {
  count = local.ahara_machines_count

  bucket = "ahara-nas-backups-${local.account_id}"

  tags = {
    Name = "ahara-nas-backups"
  }
}

resource "aws_s3_bucket_versioning" "ahara_nas_backups" {
  count = local.ahara_machines_count

  bucket = aws_s3_bucket.ahara_nas_backups[0].id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "ahara_nas_backups" {
  count = local.ahara_machines_count

  bucket = aws_s3_bucket.ahara_nas_backups[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.ahara_nas_backups[0].arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "ahara_nas_backups" {
  count = local.ahara_machines_count

  bucket                  = aws_s3_bucket.ahara_nas_backups[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Lifecycle expiration rules apply only to daily/ and weekly/ prefixes. They
# deliberately do NOT apply to restic/ because `restic forget --prune` owns
# packfile retention and S3 object expiration would corrupt restic snapshots.
resource "aws_s3_bucket_lifecycle_configuration" "ahara_nas_backups" {
  count = local.ahara_machines_count

  bucket = aws_s3_bucket.ahara_nas_backups[0].id

  rule {
    id     = "daily-retention"
    status = "Enabled"

    filter {
      prefix = "daily/"
    }

    expiration {
      days = 30
    }

    noncurrent_version_expiration {
      noncurrent_days = 14
    }
  }

  rule {
    id     = "weekly-retention"
    status = "Enabled"

    filter {
      prefix = "weekly/"
    }

    expiration {
      days = 180
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }

  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "ahara_nas_machine" {
  count = local.ahara_machines_count

  statement {
    sid    = "WriteAndVerifyBackups"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
    ]
    resources = ["${aws_s3_bucket.ahara_nas_backups[0].arn}/*"]
  }

  statement {
    sid       = "ManageResticBackups"
    effect    = "Allow"
    actions   = ["s3:DeleteObject"]
    resources = ["${aws_s3_bucket.ahara_nas_backups[0].arn}/restic/*"]
  }

  statement {
    sid       = "ListBackupBucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.ahara_nas_backups[0].arn]
  }

  statement {
    sid    = "WrapAndUnwrapBackupKey"
    effect = "Allow"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:GenerateDataKey",
      "kms:DescribeKey",
    ]
    resources = [aws_kms_key.ahara_nas_backups[0].arn]
  }

  statement {
    sid    = "SendOperationalAlertEmails"
    effect = "Allow"
    actions = [
      "ses:SendEmail",
      "ses:SendRawEmail",
    ]
    resources = ["arn:${data.aws_partition.current.partition}:ses:us-east-1:${local.account_id}:identity/ahara.io"]

    condition {
      test     = "StringEquals"
      variable = "ses:FromAddress"
      values   = ["alerts@ahara.io"]
    }
  }

  statement {
    sid       = "PublishNasHeartbeatMetric"
    effect    = "Allow"
    actions   = ["cloudwatch:PutMetricData"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["Ahara/NAS"]
    }
  }
}

module "ahara_nas_machine_role" {
  count  = local.ahara_machines_count
  source = "../modules/machine-role"

  prefix      = "appliance"
  name        = "nas"
  policy_json = data.aws_iam_policy_document.ahara_nas_machine[0].json

  entry_role_arn               = aws_iam_role.ahara_machines_entry[0].arn
  read_entry_role_arn_from_ssm = false
}

output "ahara_nas_backups_bucket" {
  description = "Bucket holding the NAS appliance's scheduled age-encrypted backups."
  value       = local.ahara_machines_enabled ? aws_s3_bucket.ahara_nas_backups[0].id : ""
}

output "ahara_nas_machine_role_arn" {
  description = "IAM role ARN assumed by spiffe://ahara/appliance/nas via Roles Anywhere."
  value       = local.ahara_machines_enabled ? module.ahara_nas_machine_role[0].role_arn : ""
}
