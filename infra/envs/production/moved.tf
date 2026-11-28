# The refactor into modules (2026-11-28): each resource's old root address -> its
# address in a module, so Terraform moves it in state instead of replacing it. Safe
# to delete once every state that used the old layout has been applied with these.

moved {
  from = google_project_service.enabled
  to   = module.project_services.google_project_service.enabled
}

moved {
  from = google_compute_network.main
  to   = module.network.google_compute_network.main
}

moved {
  from = google_compute_subnetwork.main
  to   = module.network.google_compute_subnetwork.main
}

moved {
  from = random_password.airflow_db
  to   = module.airflow_secrets.random_password.airflow_db
}

moved {
  from = random_password.airflow_admin
  to   = module.airflow_secrets.random_password.airflow_admin
}

moved {
  from = random_password.airflow_jwt
  to   = module.airflow_secrets.random_password.airflow_jwt
}

moved {
  from = random_bytes.airflow_fernet
  to   = module.airflow_secrets.random_bytes.airflow_fernet
}

moved {
  from = google_secret_manager_secret.airflow_db_password
  to   = module.airflow_secrets.google_secret_manager_secret.airflow_db_password
}

moved {
  from = google_secret_manager_secret_version.airflow_db_password
  to   = module.airflow_secrets.google_secret_manager_secret_version.airflow_db_password
}

moved {
  from = google_secret_manager_secret.airflow_admin_password
  to   = module.airflow_secrets.google_secret_manager_secret.airflow_admin_password
}

moved {
  from = google_secret_manager_secret_version.airflow_admin_password
  to   = module.airflow_secrets.google_secret_manager_secret_version.airflow_admin_password
}

moved {
  from = google_secret_manager_secret.airflow_fernet_key
  to   = module.airflow_secrets.google_secret_manager_secret.airflow_fernet_key
}

moved {
  from = google_secret_manager_secret_version.airflow_fernet_key
  to   = module.airflow_secrets.google_secret_manager_secret_version.airflow_fernet_key
}

moved {
  from = google_secret_manager_secret.airflow_jwt_secret
  to   = module.airflow_secrets.google_secret_manager_secret.airflow_jwt_secret
}

moved {
  from = google_secret_manager_secret_version.airflow_jwt_secret
  to   = module.airflow_secrets.google_secret_manager_secret_version.airflow_jwt_secret
}

moved {
  from = google_service_account.airflow_vm
  to   = module.airflow_vm.google_service_account.airflow_vm
}

moved {
  from = google_project_iam_member.airflow_vm
  to   = module.airflow_vm.google_project_iam_member.airflow_vm
}

moved {
  from = google_secret_manager_secret_iam_member.airflow_vm
  to   = module.airflow_vm.google_secret_manager_secret_iam_member.airflow_vm
}

moved {
  from = google_compute_disk.airflow_data
  to   = module.airflow_vm.google_compute_disk.airflow_data
}

moved {
  from = google_compute_resource_policy.airflow_data_snapshots
  to   = module.airflow_vm.google_compute_resource_policy.airflow_data_snapshots
}

moved {
  from = google_compute_disk_resource_policy_attachment.airflow_data_snapshots
  to   = module.airflow_vm.google_compute_disk_resource_policy_attachment.airflow_data_snapshots
}

moved {
  from = google_compute_firewall.airflow_iap
  to   = module.airflow_vm.google_compute_firewall.airflow_iap
}

moved {
  from = google_compute_instance.airflow
  to   = module.airflow_vm.google_compute_instance.airflow
}

moved {
  from = google_storage_bucket.dvc
  to   = module.dvc_bucket.google_storage_bucket.dvc
}

moved {
  from = google_storage_bucket_iam_member.airflow_vm_dvc_read
  to   = module.dvc_bucket.google_storage_bucket_iam_member.reader["airflow_vm"]
}

moved {
  from = google_storage_bucket_iam_member.airflow_vm_dvc_write_production
  to   = module.dvc_bucket.google_storage_bucket_iam_member.prefix_writer["airflow_vm_production"]
}

moved {
  from = google_iam_workload_identity_pool.github
  to   = module.github_deploy.google_iam_workload_identity_pool.github
}

moved {
  from = google_iam_workload_identity_pool_provider.github
  to   = module.github_deploy.google_iam_workload_identity_pool_provider.github
}

moved {
  from = google_service_account.github_deploy
  to   = module.github_deploy.google_service_account.github_deploy
}

moved {
  from = google_service_account_iam_member.github_deploy_wif
  to   = module.github_deploy.google_service_account_iam_member.github_deploy_wif
}

moved {
  from = google_project_iam_member.github_deploy_compute_viewer
  to   = module.github_deploy.google_project_iam_member.github_deploy_compute_viewer
}

moved {
  from = google_iap_tunnel_instance_iam_member.github_deploy
  to   = module.github_deploy.google_iap_tunnel_instance_iam_member.github_deploy
}

moved {
  from = google_compute_instance_iam_member.github_deploy_os_admin_login
  to   = module.github_deploy.google_compute_instance_iam_member.github_deploy_os_admin_login
}

moved {
  from = google_service_account_iam_member.github_deploy_act_as_vm
  to   = module.github_deploy.google_service_account_iam_member.github_deploy_act_as_vm
}
