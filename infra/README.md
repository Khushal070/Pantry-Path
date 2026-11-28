# Infrastructure (Terraform)

GCP infrastructure for Pantry Path, in the usual modules + environments layout:

```
infra/
├── modules/                  one concern each, no provider config, no state
│   ├── project-services/     the project's APIs
│   ├── network/              custom VPC and subnet
│   ├── airflow-secrets/      Airflow's 4 generated secrets (Secret Manager)
│   ├── airflow-vm/           Airflow VM, its service account, persistent data disk,
│   │   └── scripts/          daily snapshots, IAP firewall rule, startup script
│   ├── dvc-bucket/           DVC remote bucket, one prefix per environment
│   └── github-deploy/        workload identity federation for GitHub Actions and the
│                             deploy account (SSH to the Airflow VM only)
├── envs/
│   └── production/           a Terraform root: backend, providers, variables, and
│                             the modules wired together (main.tf)
└── gcp/bootstrap.sh          the model pipeline's earlier setup script (not Terraform)
```

Everything runs from an environment folder. A new environment (e.g. `envs/staging/`)
is a copy of `envs/production/` with its own state prefix and values.

## State

Remote state in the versioned bucket `gs://arched-catwalk-516022-d2-tfstate`, created by
hand once and not managed by Terraform. Production's prefix is `infra/` (it predates
`envs/`). `envs/production/moved.tf` maps the resources' addresses from before the
module layout; keep it until every checkout of the state has applied once.

## Credentials

Terraform uses Application Default Credentials: either your own login
(`gcloud auth application-default login`) or a service account key:

```bash
export GOOGLE_APPLICATION_CREDENTIALS=/path/to/key.json   # never commit it
```

`terraform plan` prints the identity in use (`terraform_identity`).

## Usage

```bash
cd infra/envs/production
cp terraform.tfvars.example terraform.tfvars        # fill in project_id (gitignored)
terraform init
terraform plan
terraform apply
```

Useful outputs: `terraform output airflow_vm` (SSH command), `dvc_remotes`, and
`github_actions` (the two GitHub repository variables the deploy workflow needs).
