output "workload_identity_provider" {
  value       = google_iam_workload_identity_pool_provider.github.name
  description = "GitHub repository variable GCP_WORKLOAD_IDENTITY_PROVIDER"
}

output "service_account_email" {
  value       = google_service_account.github_deploy.email
  description = "GitHub repository variable GCP_DEPLOY_SERVICE_ACCOUNT"
}
