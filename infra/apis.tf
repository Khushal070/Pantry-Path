# APIs the deployed components need. disable_on_destroy = false: removing a line here (or
# destroying) leaves the API on, since turning one off can break resources Terraform
# doesn't manage.
locals {
  services = [
    "cloudresourcemanager.googleapis.com", # Terraform reads and edits project IAM
    "serviceusage.googleapis.com",         # enabling APIs
    "iam.googleapis.com",                  # service accounts
    "iamcredentials.googleapis.com",       # GitHub Actions: workload identity federation
    "sts.googleapis.com",                  #   (token exchange)
    "artifactregistry.googleapis.com",     # container images
    "run.googleapis.com",                  # backend, frontend, model server
    "secretmanager.googleapis.com",        # API keys, the Airflow database password
    "compute.googleapis.com",              # the Airflow VM
    "iap.googleapis.com",                  # SSH / Airflow UI tunnel to the VM
    "oslogin.googleapis.com",              # SSH keys for OS Login (people and the deploy)
    "storage.googleapis.com",              # DVC store, pipeline data
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ]
}

resource "google_project_service" "enabled" {
  for_each           = toset(local.services)
  service            = each.value
  disable_on_destroy = false
}
