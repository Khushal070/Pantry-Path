output "project" {
  value = {
    id     = data.google_project.this.project_id
    number = data.google_project.this.number
  }
}

output "terraform_identity" {
  value = data.google_client_openid_userinfo.me.email
}

output "airflow_vm" {
  value = {
    name            = module.airflow_vm.instance_name
    zone            = module.airflow_vm.zone
    service_account = module.airflow_vm.service_account_email
    data_disk       = module.airflow_vm.data_disk
    ssh             = "gcloud compute ssh ${module.airflow_vm.instance_name} --zone ${module.airflow_vm.zone} --tunnel-through-iap"
  }
}

output "dvc_remotes" {
  value = module.dvc_bucket.remotes
}

# Set these as GitHub repository variables (Settings -> Secrets and variables -> Actions)
output "github_actions" {
  value = {
    GCP_WORKLOAD_IDENTITY_PROVIDER = module.github_deploy.workload_identity_provider
    GCP_DEPLOY_SERVICE_ACCOUNT     = module.github_deploy.service_account_email
  }
}
