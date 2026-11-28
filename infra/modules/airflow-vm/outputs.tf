output "instance_name" {
  value = google_compute_instance.airflow.name
}

output "zone" {
  value = google_compute_instance.airflow.zone
}

output "data_disk" {
  value = google_compute_disk.airflow_data.name
}

output "service_account_email" {
  value = google_service_account.airflow_vm.email
}

output "service_account_name" {
  value       = google_service_account.airflow_vm.name
  description = "Full resource name, for IAM bindings on the account itself"
}

output "service_account_member" {
  value = google_service_account.airflow_vm.member
}
