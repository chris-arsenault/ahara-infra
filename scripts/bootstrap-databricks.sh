#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )); then
  printf 'Usage: %s [databricks-account-admin-profile]\n' "$0" >&2
  exit 2
fi

if (( $# == 1 )); then
  export DATABRICKS_CONFIG_PROFILE="$1"
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="${ROOT_DIR}/infrastructure/terraform/databricks-bootstrap"

terraform -chdir="${TF_DIR}" init -input=false -reconfigure \
  -backend-config="bucket=${STATE_BUCKET:-tfstate-559098897826}"
terraform -chdir="${TF_DIR}" apply
