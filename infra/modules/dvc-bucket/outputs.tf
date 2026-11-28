output "bucket" {
  value = google_storage_bucket.dvc.name
}

output "remotes" {
  value       = { for env in var.environments : env => "gs://${google_storage_bucket.dvc.name}/${env}/dvcstore" }
  description = "DVC remote URL per environment"
}
