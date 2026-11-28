# GCE VM that runs Airflow (data-pipeline/docker-compose.yaml) with Docker Compose,
# including Airflow's Postgres. Postgres data and the repo copy with the pipeline's
# outputs live on a separate persistent disk (mounted at /mnt/disks/data), so they
# survive restarts and even a rebuilt VM.
#
# No public ports: SSH and the Airflow UI go through an IAP tunnel, e.g.
#   gcloud compute ssh pantrypath-airflow --zone us-east1-b --tunnel-through-iap
#   gcloud compute start-iap-tunnel pantrypath-airflow 8080 --local-host-port=localhost:8080 --zone us-east1-b
# The external IP is only for outbound traffic (image pulls, data downloads, APIs).

# ---- Service account: only what Airflow on the VM needs ----

resource "google_service_account" "airflow_vm" {
  account_id   = "pp-airflow-vm"
  display_name = "Pantry Path Airflow VM"
}

resource "google_project_iam_member" "airflow_vm" {
  for_each = toset([
    "roles/logging.logWriter", # VM and container logs
    "roles/monitoring.metricWriter",
  ])
  project = var.project_id
  role    = each.value
  member  = google_service_account.airflow_vm.member
}

# Read only Airflow's secrets (airflow-secrets module), not every secret in the project
resource "google_secret_manager_secret_iam_member" "airflow_vm" {
  for_each  = var.secret_ids
  secret_id = each.value
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.airflow_vm.member
}

# ---- Data disk: kept apart from the VM's lifecycle ----

resource "google_compute_disk" "airflow_data" {
  name = "pantrypath-airflow-data"
  zone = var.zone
  type = "pd-balanced"
  size = var.data_disk_gb

  # Terraform refuses to delete it: losing it loses Airflow's database
  lifecycle {
    prevent_destroy = true
  }
}

# Daily snapshots, kept 7 days: backups of Airflow's database
resource "google_compute_resource_policy" "airflow_data_snapshots" {
  name   = "pantrypath-airflow-data-daily"
  region = var.region
  snapshot_schedule_policy {
    schedule {
      daily_schedule {
        days_in_cycle = 1
        start_time    = "04:00" # UTC
      }
    }
    retention_policy {
      max_retention_days    = 7
      on_source_disk_delete = "KEEP_AUTO_SNAPSHOTS"
    }
  }
}

resource "google_compute_disk_resource_policy_attachment" "airflow_data_snapshots" {
  name = google_compute_resource_policy.airflow_data_snapshots.name
  disk = google_compute_disk.airflow_data.name
  zone = var.zone
}

# ---- Firewall: the only way in ----

# IAP's TCP forwarding range: SSH and the Airflow UI, for VMs tagged "airflow"
resource "google_compute_firewall" "airflow_iap" {
  name          = "pantrypath-allow-iap-airflow"
  network       = var.network_name
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["airflow"]
  allow {
    protocol = "tcp"
    ports    = ["22", "8080"]
  }
}

# ---- VM ----

resource "google_compute_instance" "airflow" {
  name         = "pantrypath-airflow"
  zone         = var.zone
  machine_type = var.machine_type
  tags         = ["airflow"]

  # Lets Terraform stop the VM to change the machine type
  allow_stopping_for_update = true

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-13"
      size  = 50 # GB: Docker image + the 8 GB Open Food Facts download + headroom
      type  = "pd-balanced"
    }
  }

  # Shows up in the VM as /dev/disk/by-id/google-airflow-data
  attached_disk {
    source      = google_compute_disk.airflow_data.id
    device_name = "airflow-data"
  }

  network_interface {
    subnetwork = var.subnetwork_id
    access_config {} # ephemeral external IP for outbound traffic
  }

  service_account {
    email  = google_service_account.airflow_vm.email
    scopes = ["cloud-platform"] # access is limited by the account's roles above
  }

  metadata = {
    enable-oslogin = "TRUE" # SSH keys tied to Google accounts and IAM
    # As a metadata key (not metadata_startup_script), so editing the script updates the
    # VM in place instead of recreating it; it runs on the next boot
    startup-script = file("${path.module}/scripts/airflow-vm-startup.sh")
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }
}
