#!/usr/bin/env bash
# Runs docker compose on the Airflow VM (infra/modules/airflow-vm) with the GCP override and
# Airflow's secrets from Secret Manager. Use it for every compose command on the VM:
#
#   scripts/gcp-compose.sh up -d --build
#   scripts/gcp-compose.sh ps
#   scripts/gcp-compose.sh logs -f airflow-scheduler
#
# The secrets (infra/modules/airflow-secrets) are read with the VM's service account and passed to
# compose as environment variables only: nothing is written to disk. Containers keep the
# values they were created with, so Docker's restarts after a reboot don't need this.
set -euo pipefail
cd "$(dirname "$0")/.."   # data-pipeline/

secret() {
  local value
  value="$(gcloud secrets versions access latest --secret "$1" --quiet)"
  # Never fall back to compose's local defaults on the VM
  [[ -n "$value" ]] || { echo "error: secret $1 is empty" >&2; exit 1; }
  printf '%s' "$value"
}

AIRFLOW_DB_PASSWORD="$(secret airflow-db-password)"
_AIRFLOW_WWW_USER_PASSWORD="$(secret airflow-admin-password)"
FERNET_KEY="$(secret airflow-fernet-key)"
AIRFLOW__API_AUTH__JWT_SECRET="$(secret airflow-jwt-secret)"
export AIRFLOW_DB_PASSWORD _AIRFLOW_WWW_USER_PASSWORD FERNET_KEY AIRFLOW__API_AUTH__JWT_SECRET

exec docker compose -f docker-compose.yaml -f docker-compose.gcp.yaml "$@"
