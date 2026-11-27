# Infrastructure (Terraform)

GCP infrastructure for Pantry Path. Two roots:

| Root         | What it manages                                   | State                    |
|--------------|---------------------------------------------------|--------------------------|
| `bootstrap/` | The GCS bucket for Terraform state (run once)     | local, gitignored        |
| `infra/`     | Everything else: APIs now; registry, Cloud Run, … | `gs://<project>-tfstate` |

No project ID is committed. Locally it comes from `infra/terraform.tfvars` (copy the
`.example`); in CI it comes from `TF_VAR_project_id`.

## Credentials

Terraform uses Application Default Credentials: either your own login
(`gcloud auth application-default login`) or a service account key:

```bash
export GOOGLE_APPLICATION_CREDENTIALS=/path/to/key.json   # never commit it
```

Check that the account can manage the project's services (read-only):

```bash
GCP_PROJECT_ID=<project> bash infra/check-permissions.sh
```

The script tests permissions at the project level. An account with `roles/owner` shows
the `storage.buckets.*` / `storage.objects.*` checks as missing because Owner reaches
buckets through per-bucket bindings. Applying `bootstrap/` is the real test for storage.

## First run

```bash
cd infra/bootstrap
terraform init
terraform apply -var project_id=<project>          # creates <project>-tfstate

cd ..                                               # infra/
cp terraform.tfvars.example terraform.tfvars        # fill in project_id
terraform init -backend-config="bucket=<project>-tfstate"
terraform plan                                      # prints project + identity
terraform apply
```
