# Secrets for Airflow on the VM, generated here and stored in Secret Manager:
#   airflow-db-password     Postgres (the postgres container and Airflow's connection)
#   airflow-admin-password  the Airflow UI's admin login
#   airflow-fernet-key      encrypts connection passwords and variables in Postgres
#   airflow-jwt-secret      signs tokens between Airflow's components
# data-pipeline/scripts/gcp-compose.sh reads them at deploy time, so they're never in
# the repo. They are in Terraform's state, so the state bucket must stay private.
#
# The two passwords are only applied the first time: Postgres sets its password when it
# initializes an empty data folder, and airflow-init creates the admin user only if it's
# missing. Rotating one means changing it inside Postgres / Airflow as well. Don't
# replace the Fernet key without rotating it in Airflow first: anything encrypted with
# the old key becomes unreadable.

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

# Letters and digits only: it's passed through Compose, where "$" would need escaping
resource "random_password" "airflow_admin" {
  length  = 24
  special = false
}

resource "google_secret_manager_secret" "airflow_admin_password" {
  secret_id = "airflow-admin-password"
  replication {
    auto {}
  }
  depends_on = [google_project_service.enabled]
}

resource "google_secret_manager_secret_version" "airflow_admin_password" {
  secret      = google_secret_manager_secret.airflow_admin_password.id
  secret_data = random_password.airflow_admin.result
}

# Fernet keys are 32 random bytes, URL-safe base64 (Terraform gives standard base64)
resource "random_bytes" "airflow_fernet" {
  length = 32
}

resource "google_secret_manager_secret" "airflow_fernet_key" {
  secret_id = "airflow-fernet-key"
  replication {
    auto {}
  }
  depends_on = [google_project_service.enabled]
}

resource "google_secret_manager_secret_version" "airflow_fernet_key" {
  secret      = google_secret_manager_secret.airflow_fernet_key.id
  secret_data = replace(replace(random_bytes.airflow_fernet.base64, "+", "-"), "/", "_")
}

resource "random_password" "airflow_jwt" {
  length  = 64
  special = false
}

resource "google_secret_manager_secret" "airflow_jwt_secret" {
  secret_id = "airflow-jwt-secret"
  replication {
    auto {}
  }
  depends_on = [google_project_service.enabled]
}

resource "google_secret_manager_secret_version" "airflow_jwt_secret" {
  secret      = google_secret_manager_secret.airflow_jwt_secret.id
  secret_data = random_password.airflow_jwt.result
}
