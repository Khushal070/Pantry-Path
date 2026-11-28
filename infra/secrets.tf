# Password for Airflow's Postgres (the postgres container on the Airflow VM). Generated
# here and stored in Secret Manager; the VM reads it at deploy time, so it's never in
# the repo. It is in Terraform's state, so the state bucket must stay private.

# Letters and digits only, so it can go into Airflow's SQLAlchemy URL without escaping
resource "random_password" "airflow_db" {
  length  = 32
  special = false
}

resource "google_secret_manager_secret" "airflow_db_password" {
  secret_id = "airflow-db-password"
  replication {
    auto {}
  }
  depends_on = [google_project_service.enabled]
}

resource "google_secret_manager_secret_version" "airflow_db_password" {
  secret      = google_secret_manager_secret.airflow_db_password.id
  secret_data = random_password.airflow_db.result
}
