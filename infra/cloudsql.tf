# Cloud SQL Postgres: Airflow's metadata database (replaces the postgres service in
# data-pipeline/docker-compose.yaml; same Postgres 16, database and user "airflow").
#
# Connectivity: a public IP with no authorized networks, so nothing can reach it
# directly. The Airflow VM connects through the Cloud SQL Auth Proxy, authenticated by
# its service account (roles/cloudsql.client), which also encrypts the connection.

variable "airflow_db_tier" {
  type        = string
  default     = "db-g1-small" # shared core, 1.7 GB: enough for Airflow's LocalExecutor
  description = "Cloud SQL machine tier for Airflow's database"
}

resource "google_sql_database_instance" "airflow" {
  name             = "pantrypath-airflow"
  database_version = "POSTGRES_16"
  region           = var.region

  # Terraform refuses to destroy it; set to false and apply first to really delete it
  deletion_protection = true

  settings {
    edition                     = "ENTERPRISE" # shared-core tiers need Enterprise
    tier                        = var.airflow_db_tier
    availability_type           = "ZONAL"
    disk_type                   = "PD_SSD"
    disk_size                   = 10
    disk_autoresize             = true
    deletion_protection_enabled = true # also blocks deletes from the console / gcloud

    ip_configuration {
      ipv4_enabled = true
      ssl_mode     = "ENCRYPTED_ONLY"
      # no authorized_networks: only the Auth Proxy (IAM-authorized) can connect
    }

    backup_configuration {
      enabled                        = true
      start_time                     = "04:00" # UTC
      point_in_time_recovery_enabled = false
      backup_retention_settings {
        retained_backups = 7
      }
    }

    maintenance_window {
      day  = 7 # Sunday
      hour = 5 # UTC
    }

    insights_config {
      query_insights_enabled = false
    }
  }

  depends_on = [google_project_service.enabled]
}

resource "google_sql_database" "airflow" {
  name     = "airflow"
  instance = google_sql_database_instance.airflow.name
}

# Letters and digits only, so it can go into Airflow's SQLAlchemy URL without escaping
resource "random_password" "airflow_db" {
  length  = 32
  special = false
}

resource "google_sql_user" "airflow" {
  name     = "airflow"
  instance = google_sql_database_instance.airflow.name
  password = random_password.airflow_db.result
}

# The VM reads the password from here at startup; it's never written to the repo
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

output "airflow_db" {
  value = {
    connection_name = google_sql_database_instance.airflow.connection_name # for the Auth Proxy
    database        = google_sql_database.airflow.name
    user            = google_sql_user.airflow.name
    password_secret = google_secret_manager_secret.airflow_db_password.secret_id
  }
}
