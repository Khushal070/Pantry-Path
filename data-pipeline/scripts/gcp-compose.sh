#!/usr/bin/env bash
# Runs docker compose on the Airflow VM (infra/compute.tf) with the GCP override and the
# passwords from Secret Manager. Use it for every compose command on the VM:
#
#   scripts/gcp-compose.sh up -d --build
#   scripts/gcp-compose.sh ps
#   scripts/gcp-compose.sh logs -f airflow-scheduler
#
# The secrets (infra/secrets.tf) are read with the VM's service account and passed to
# compose as environment variables only: nothing is written to disk. Containers keep the
# values they were created with, so Docker's restarts after a reboot don't need this.
set -euo pipefail
cd "$(dirname "$0")/.."   # data-pipeline/

secret() {
  local value
  value="$(gcloud secrets versions access latest --secret "$1" --quiet)"
  # Never fall back to compose's local "airflow" default on the VM
  [[ -n "$value" ]] || { echo "error: secret $1 is empty" >&2; exit 1; }
  printf '%s' "$value"
}

AIRFLOW_DB_PASSWORD="$(secret airflow-db-password)"
_AIRFLOW_WWW_USER_PASSWORD="$(secret airflow-admin-password)"
export AIRFLOW_DB_PASSWORD _AIRFLOW_WWW_USER_PASSWORD

exec docker compose -f docker-compose.yaml -f docker-compose.gcp.yaml "$@"
