output "secret_ids" {
  description = "Secret Manager IDs by role, for granting access (values stay in state only)"
  value = {
    db_password    = google_secret_manager_secret.airflow_db_password.id
    admin_password = google_secret_manager_secret.airflow_admin_password.id
    fernet_key     = google_secret_manager_secret.airflow_fernet_key.id
    jwt_secret     = google_secret_manager_secret.airflow_jwt_secret.id
  }
}
