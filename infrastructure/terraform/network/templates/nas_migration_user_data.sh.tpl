#!/bin/bash
set -euxo pipefail

export DEBIAN_FRONTEND=noninteractive

# Base tools + locale (en_US.UTF-8 required to match TrueNAS PG 18 databases)
apt-get update
apt-get install -y --no-install-recommends \
  age \
  ca-certificates \
  curl \
  docker.io \
  docker-compose-v2 \
  git \
  gnupg \
  jq \
  locales \
  lsb-release \
  python3 \
  unzip

sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen en_US.UTF-8
update-locale LANG=en_US.UTF-8

# Install AWS CLI v2
if ! command -v aws >/dev/null 2>&1; then
  curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
  unzip -q /tmp/awscliv2.zip -d /tmp
  /tmp/aws/install
  rm -rf /tmp/aws /tmp/awscliv2.zip
fi

# Add official PGDG repository for stock PostgreSQL 18 + pgvector + PostGIS
install -d /usr/share/postgresql-common/pgdg
curl -fsSL -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc \
  https://www.postgresql.org/media/keys/ACCC4CF8.asc
echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt $(lsb_release -cs)-pgdg main" \
  > /etc/apt/sources.list.d/pgdg.list

apt-get update
apt-get install -y --no-install-recommends \
  postgresql-18 \
  postgresql-18-pgvector \
  postgresql-18-postgis-3

# Recreate empty PG 18 cluster explicitly with UTF8 / en_US.UTF-8 matching TrueNAS
pg_dropcluster --stop 18 main || true
pg_createcluster 18 main --encoding=UTF8 --locale=en_US.UTF-8

PG_CONF="/etc/postgresql/18/main/conf.d/99-migration.conf"
cat > "$PG_CONF" <<'EOF'
listen_addresses = '*'
port = 5432
password_encryption = 'scram-sha-256'
max_connections = 200
shared_buffers = '4GB'
work_mem = '32MB'
maintenance_work_mem = '1GB'
effective_cache_size = '10GB'
synchronous_commit = on
fsync = on
full_page_writes = on
log_connections = on
log_disconnections = on
EOF

PG_HBA="/etc/postgresql/18/main/pg_hba.conf"
cat > "$PG_HBA" <<EOF
local   all             postgres                                peer
local   all             all                                     scram-sha-256
host    all             all             127.0.0.1/32            scram-sha-256
host    all             all             ${VPC_CIDR}             scram-sha-256
host    all             all             ${HOME_LAN_CIDR}        scram-sha-256
host    all             all             172.16.0.0/12           scram-sha-256
EOF

systemctl enable --now postgresql
systemctl enable --now docker

# Clone ahara-nas migration scripts for one-command pg-restore.sh / pg-verify.sh
git clone --depth 1 https://github.com/chris-arsenault/ahara-nas.git /opt/ahara-nas || true

# Stage directories for temporary Sulion control plane + TEI (started only
# after PG 18 restore passes verification and master.key is placed).
install -d -m 0700 /opt/sulion-migration /opt/sulion-migration/broker /opt/sulion-migration/tei-cache

cat > /opt/sulion-migration/README.txt <<EOF
Temporary Phase 3 Migration Host Ready
======================================
Backup bucket : s3://${BACKUP_BUCKET}
PG 18 cluster : empty, UTF8 / en_US.UTF-8, pgvector + pg_trgm + postgis installed
Migration CLI : /opt/ahara-nas/scripts/pg-migration/

Next steps:
  1. Set a temporary bootstrap password for local postgres if restoring over TCP:
       sudo -u postgres psql -c "ALTER USER postgres PASSWORD '...';"
  2. Restore from S3 with parallel workers:
       /opt/ahara-nas/scripts/pg-migration/pg-restore.sh \\
         --archive s3://${BACKUP_BUCKET}/...tar.gz.age \\
         --manifest s3://${BACKUP_BUCKET}/...manifest.json \\
         --age-identity /tmp/backup.age.key \\
         --target-url postgres://postgres:<pw>@127.0.0.1:5432/postgres \\
         --confirm-target 127.0.0.1:5432 \\
         --jobs 4 \\
         --out-checks /tmp/expected-checks.json
  3. Verify with pg-verify.sh before enabling any writers.
EOF
