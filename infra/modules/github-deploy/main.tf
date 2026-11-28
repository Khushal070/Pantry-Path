# GitHub Actions -> GCP without key files: workload identity federation.
#
# GitHub's OIDC token is exchanged for short-lived credentials of pp-github-deploy.
# The provider only accepts tokens from one repository's main branch, so workflows on
# other branches, forks and pull requests can't log in at all.
#
# pp-github-deploy can do one thing: SSH to the Airflow VM through IAP with sudo (to run
# the deploy script). It has no access to the data bucket, secrets or anything else.

resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-actions"
  display_name                       = "GitHub Actions (main only)"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  attribute_condition = "assertion.repository == '${var.github_repository}' && assertion.ref == 'refs/heads/main'"
}

resource "google_service_account" "github_deploy" {
  account_id   = "pp-github-deploy"
  display_name = "Pantry Path GitHub deploy"
}

# Workflows from the repository (main only, via the provider's condition) act as it
resource "google_service_account_iam_member" "github_deploy_wif" {
  service_account_id = google_service_account.github_deploy.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repository}"
}

# ---- What the deploy account may do: SSH to the Airflow VM, nothing else ----

# `gcloud compute ssh` reads the instance and project metadata (OS Login settings)
resource "google_project_iam_member" "github_deploy_compute_viewer" {
  project = var.project_id
  role    = "roles/compute.viewer"
  member  = google_service_account.github_deploy.member
}

# The IAP tunnel to this VM only
resource "google_iap_tunnel_instance_iam_member" "github_deploy" {
  instance = var.vm_instance_name
  zone     = var.vm_zone
  role     = "roles/iap.tunnelResourceAccessor"
  member   = google_service_account.github_deploy.member
}

# OS Login with sudo on this VM only (the deploy script runs docker as root)
resource "google_compute_instance_iam_member" "github_deploy_os_admin_login" {
  instance_name = var.vm_instance_name
  zone          = var.vm_zone
  role          = "roles/compute.osAdminLogin"
  member        = google_service_account.github_deploy.member
}

# OS Login requires it for a VM that runs as a service account
resource "google_service_account_iam_member" "github_deploy_act_as_vm" {
  service_account_id = var.vm_service_account_name
  role               = "roles/iam.serviceAccountUser"
  member             = google_service_account.github_deploy.member
}
