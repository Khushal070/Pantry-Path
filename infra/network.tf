# Custom-mode VPC for Pantry Path: subnets only where we create them, and no firewall
# rules except our own (the "default" network opens SSH and RDP to the internet).
#
# With no rules, GCP blocks all ingress and allows all egress. Cloud SQL and Cloud Run
# live outside the VPC: the VM reaches Cloud SQL through the Auth Proxy.

variable "subnet_cidr" {
  type        = string
  default     = "10.10.0.0/24" # 252 usable addresses in var.region
  description = "IP range of the main subnet"
}

resource "google_compute_network" "main" {
  name                    = "pantrypath-vpc"
  auto_create_subnetworks = false # custom mode
  routing_mode            = "REGIONAL"
  depends_on              = [google_project_service.enabled]
}

resource "google_compute_subnetwork" "main" {
  name          = "pantrypath-${var.region}"
  network       = google_compute_network.main.id
  region        = var.region
  ip_cidr_range = var.subnet_cidr

  # VMs can reach Google APIs (Storage, Secret Manager, ...) over Google's network,
  # and still could if they lost their external IP
  private_ip_google_access = true
}

# IAP's TCP forwarding range: SSH and the Airflow UI, for VMs tagged "airflow"
resource "google_compute_firewall" "airflow_iap" {
  name          = "pantrypath-allow-iap-airflow"
  network       = google_compute_network.main.name
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["airflow"]
  allow {
    protocol = "tcp"
    ports    = ["22", "8080"]
  }
}
