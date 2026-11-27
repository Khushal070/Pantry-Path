#!/usr/bin/env bash
# Checks that the credentials Terraform will use can manage the project's services.
# It asks GCP (projects.testIamPermissions) which of the permissions below the caller holds,
# so it stays accurate if the account moves from Owner to narrower roles. Read-only.
#
#   GOOGLE_APPLICATION_CREDENTIALS=path/to/key.json GCP_PROJECT_ID=<project> \
#     bash infra/check-permissions.sh
#
# Without GOOGLE_APPLICATION_CREDENTIALS it checks the active gcloud account.
# Exit code 1 if any permission is missing.
set -euo pipefail
: "${GCP_PROJECT_ID:?set GCP_PROJECT_ID}"

if [[ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ]]; then
  export CLOUDSDK_CONFIG="$(mktemp -d)"   # don't touch the user's gcloud login
  trap 'rm -rf "$CLOUDSDK_CONFIG"' EXIT
  gcloud auth activate-service-account --key-file "$GOOGLE_APPLICATION_CREDENTIALS" --quiet 2>/dev/null
fi
who="$(gcloud config get-value account 2>/dev/null)"
token="$(gcloud auth print-access-token)"

# Grouped by what they let Terraform do. testIamPermissions takes at most 100 per call.
perms=(
  # Terraform basics: read the project, enable APIs, edit project IAM
  resourcemanager.projects.get
  resourcemanager.projects.getIamPolicy
  resourcemanager.projects.setIamPolicy
  serviceusage.services.list
  serviceusage.services.enable
  # Service accounts and GitHub workload identity federation
  iam.serviceAccounts.create
  iam.serviceAccounts.get
  iam.serviceAccounts.setIamPolicy
  iam.serviceAccounts.actAs
  iam.workloadIdentityPools.create
  iam.workloadIdentityPoolProviders.create
  # State bucket, DVC store, pipeline data
  storage.buckets.create
  storage.buckets.get
  storage.buckets.setIamPolicy
  storage.objects.create
  storage.objects.get
  # Container images
  artifactregistry.repositories.create
  artifactregistry.repositories.get
  # Backend, frontend, model server
  run.services.create
  run.services.update
  run.services.setIamPolicy
  # API keys
  secretmanager.secrets.create
  secretmanager.versions.add
)

body="$(printf '"%s",' "${perms[@]}")"
resp="$(curl -sS -X POST \
  -H "Authorization: Bearer $token" -H "Content-Type: application/json" \
  -d "{\"permissions\":[${body%,}]}" \
  "https://cloudresourcemanager.googleapis.com/v1/projects/${GCP_PROJECT_ID}:testIamPermissions")"

PERMS="${perms[*]}" python3 -c '
import json, os, sys
resp = json.loads(sys.argv[1])
if "error" in resp:
    sys.exit("error: " + resp["error"].get("message", str(resp["error"])))
granted = set(resp.get("permissions", []))
missing = [p for p in os.environ["PERMS"].split() if p not in granted]
print(f"account: {sys.argv[2]}\nproject: {sys.argv[3]}")
print(f"granted: {len(granted)}/{len(granted) + len(missing)}")
for p in missing:
    print("  missing:", p)
sys.exit(1 if missing else 0)
' "$resp" "$who" "$GCP_PROJECT_ID"
