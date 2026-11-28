# Infrastructure (Terraform)

GCP infrastructure for Pantry Path. `infra/` is the Terraform root; state lives in the
versioned GCS bucket `gs://arched-catwalk-516022-d2-tfstate` (prefix `infra/`), created
by hand once and not managed by Terraform.

The provider's project comes from `infra/terraform.tfvars` locally (copy the
`.example`; it's gitignored) and from `TF_VAR_project_id` in CI.

## Credentials

Terraform uses Application Default Credentials: either your own login
(`gcloud auth application-default login`) or a service account key:

```bash
export GOOGLE_APPLICATION_CREDENTIALS=/path/to/key.json   # never commit it
```

## Usage

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars        # fill in project_id
terraform init
terraform plan                                      # prints project + identity
terraform apply
```
