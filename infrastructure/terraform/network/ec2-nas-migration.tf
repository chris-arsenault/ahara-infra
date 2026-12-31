# =============================================================================
# Encrypted TrueNAS -> NixOS PG 18 Migration Backup Archive Bucket
#
# Retained after Phase 6 teardown as an offline age-encrypted baseline backup
# (key stored in SSM /ahara/nas-migration/age-key). The temporary EC2 host,
# security group, and IAM role/profile have been removed.
# =============================================================================

resource "aws_s3_bucket" "nas_migration_backups" {
  bucket        = "${local.prefix}-nas-migration-backups-${data.aws_caller_identity.current.account_id}"
  force_destroy = false

  tags = {
    Name    = "${local.prefix}-nas-migration-backups"
    Purpose = "Encrypted age backups for TrueNAS to NixOS PG 18 migration"
  }
}

resource "aws_s3_bucket_versioning" "nas_migration_backups" {
  bucket = aws_s3_bucket.nas_migration_backups.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "nas_migration_backups" {
  bucket = aws_s3_bucket.nas_migration_backups.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "nas_migration_backups" {
  bucket                  = aws_s3_bucket.nas_migration_backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "nas_migration_backup_bucket" {
  description = "S3 bucket for encrypted age PG 18 migration archives"
  value       = aws_s3_bucket.nas_migration_backups.bucket
}
