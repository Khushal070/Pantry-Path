# Production: everything Pantry Path runs on in GCP. Each module is one concern
# (../../modules/); this file wires them together.

# Who Terraform runs as and which project it targets: `terraform plan` prints these, a
# quick check that the right credentials are in use before anything changes.
data "google_project" "this" {}

data "google_client_openid_userinfo" "me" {}

module "project_services" {
  source = "../../modules/project-services"
  services = [
    "cloudresourcemanager.googleapis.com", # Terraform reads and edits project IAM
    "serviceusage.googleapis.com",         # enabling APIs
    "iam.googleapis.com",                  # service accounts
    "iamcredentials.googleapis.com",       # GitHub Actions: workload identity federation
    "sts.googleapis.com",                  #   (token exchange)
    "artifactregistry.googleapis.com",     # container images
    "run.googleapis.com",                  # backend, frontend, model server
    "secretmanager.googleapis.com",        # API keys, the Airflow secrets
    "compute.googleapis.com",              # the Airflow VM
    "iap.googleapis.com",                  # SSH / Airflow UI tunnel to the VM
    "oslogin.googleapis.com",              # SSH keys for OS Login (people and the deploy)
    "storage.googleapis.com",              # DVC store, pipeline data
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ]
}

module "network" {
  source      = "../../modules/network"
  name        = "pantrypath"
  region      = var.region
  subnet_cidr = var.subnet_cidr
  depends_on  = [module.project_services]
}

module "airflow_secrets" {
  source     = "../../modules/airflow-secrets"
  depends_on = [module.project_services]
}

module "airflow_vm" {
  source        = "../../modules/airflow-vm"
  project_id    = var.project_id
  region        = var.region
  zone          = var.zone
  machine_type  = var.airflow_vm_machine_type
  data_disk_gb  = var.airflow_data_disk_gb
  network_name  = module.network.network_name
  subnetwork_id = module.network.subnetwork_id
  secret_ids    = module.airflow_secrets.secret_ids
  depends_on    = [module.project_services]
}

# The pipeline's DVC remote. The VM pushes to production/ (PANTRYPATH_DVC_REMOTE in
# data-pipeline/docker-compose.gcp.yaml); staging/ has no writer yet.
module "dvc_bucket" {
  source       = "../../modules/dvc-bucket"
  name         = "${var.project_id}-dvc"
  location     = var.region
  environments = ["production", "staging"]
  readers = {
    airflow_vm = module.airflow_vm.service_account_member
  }
  prefix_writers = {
    airflow_vm_production = { member = module.airflow_vm.service_account_member, prefix = "production" }
  }
  depends_on = [module.project_services]
}

# .github/workflows/deploy-data-pipeline.yml logs in through this
module "github_deploy" {
  source                  = "../../modules/github-deploy"
  project_id              = var.project_id
  github_repository       = var.github_repository
  vm_instance_name        = module.airflow_vm.instance_name
  vm_zone                 = module.airflow_vm.zone
  vm_service_account_name = module.airflow_vm.service_account_name
  depends_on              = [module.project_services]
}
