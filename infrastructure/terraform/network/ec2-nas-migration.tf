# =============================================================================
# Temporary Phase 3 Migration Host (Stock PostgreSQL 18 + Sulion Control + TEI)
#
# Hosts stock PostgreSQL 18 (pgvector, pg_trgm, postgis, en_US.UTF-8) plus the
# Sulion control plane and text-embeddings-inference during the Supermicro
# TrueNAS -> NixOS rebuild (~4 days). Delete this file once return-migration to
# NixOS PG 18 passes all post-cutover checks.
#
# Connect via SSM (no SSH):
#   aws ssm start-session --target <nas_migration_instance_id>
# =============================================================================

data "aws_ssm_parameter" "ubuntu_2404_ami" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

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

resource "aws_security_group" "nas_migration" {
  name        = "${local.prefix}-nas-migration-sg"
  description = "Temporary Phase 3 migration host (PostgreSQL 18 + Sulion control plane)"
  vpc_id      = aws_vpc.this.id

  ingress {
    description     = "PostgreSQL 18 from VPC Lambdas (db-migrate-truenas, ci-ingest)"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.ahara_lambda.id]
  }

  ingress {
    description = "PostgreSQL 18 from home servers subnet (sulion-enclave & TrueNAS rehearsal)"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [local.home_lan_cidr]
  }

  ingress {
    description     = "Sulion frontend HTTP from shared reverse proxy"
    from_port       = 30080
    to_port         = 30080
    protocol        = "tcp"
    security_groups = [aws_security_group.reverse_proxy.id]
  }

  ingress {
    description = "Sulion node/broker/retrieval TLS channel from sulion-enclave (192.168.66.4)"
    from_port   = 30081
    to_port     = 30081
    protocol    = "tcp"
    cidr_blocks = ["192.168.66.4/32"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name       = "${local.prefix}-nas-migration-sg"
    "sg:role"  = "nas-migration"
    "sg:scope" = "temporary"
  }
}

resource "aws_iam_role" "nas_migration" {
  name_prefix        = "${local.prefix}-nas-mig-"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

resource "aws_iam_instance_profile" "nas_migration" {
  name_prefix = "${local.prefix}-nas-mig-"
  role        = aws_iam_role.nas_migration.name
}

resource "aws_iam_role_policy_attachment" "nas_migration_ssm" {
  role       = aws_iam_role.nas_migration.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "nas_migration_access" {
  name = "${local.prefix}-nas-migration-access"
  role = aws_iam_role.nas_migration.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "MigrationBackupBucket"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
          "s3:GetObject",
          "s3:PutObject"
        ]
        Resource = [
          aws_s3_bucket.nas_migration_backups.arn,
          "${aws_s3_bucket.nas_migration_backups.arn}/*"
        ]
      },
      {
        Sid    = "SulionArchiveAndUploads"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::sulion-archive-${data.aws_caller_identity.current.account_id}",
          "arn:aws:s3:::sulion-archive-${data.aws_caller_identity.current.account_id}/*",
          "arn:aws:s3:::sulion-uploads-${data.aws_caller_identity.current.account_id}",
          "arn:aws:s3:::sulion-uploads-${data.aws_caller_identity.current.account_id}/*"
        ]
      },
      {
        Sid    = "SulionAndMigrationSSMRead"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = [
          "arn:aws:ssm:us-east-1:${data.aws_caller_identity.current.account_id}:parameter/ahara/sulion/*",
          "arn:aws:ssm:us-east-1:${data.aws_caller_identity.current.account_id}:parameter/ahara/truenas-db/*",
          "arn:aws:ssm:us-east-1:${data.aws_caller_identity.current.account_id}:parameter/ahara/nas-migration/*",
          "arn:aws:ssm:us-east-1:${data.aws_caller_identity.current.account_id}:parameter/ahara/cognito/*"
        ]
      }
    ]
  })
}

resource "aws_instance" "nas_migration" {
  ami                    = data.aws_ssm_parameter.ubuntu_2404_ami.value
  instance_type          = "t3.xlarge"
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.nas_migration.id]
  iam_instance_profile   = aws_iam_instance_profile.nas_migration.name

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    encrypted   = true
    volume_size = 250
    volume_type = "gp3"
    iops        = 3000
    throughput  = 500
  }

  user_data = templatefile("${path.module}/templates/nas_migration_user_data.sh.tpl", {
    BACKUP_BUCKET = aws_s3_bucket.nas_migration_backups.bucket
    VPC_CIDR      = local.vpc_cidr
    HOME_LAN_CIDR = local.home_lan_cidr
  })

  tags = {
    Name    = "${local.prefix}-nas-migration-pg18"
    Purpose = "Temporary PG 18 and Sulion control plane during Supermicro NixOS rebuild"
  }
}

output "nas_migration_instance_id" {
  description = "Instance ID for SSM session to temporary PG 18 + Sulion migration host"
  value       = aws_instance.nas_migration.id
}

output "nas_migration_private_ip" {
  description = "Private IP of temporary PG 18 + Sulion migration host"
  value       = aws_instance.nas_migration.private_ip
}

output "nas_migration_backup_bucket" {
  description = "S3 bucket for encrypted age PG 18 migration archives"
  value       = aws_s3_bucket.nas_migration_backups.bucket
}
