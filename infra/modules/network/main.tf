# Custom-mode VPC: subnets only where we create them, and no firewall rules except the
# ones callers add (the "default" network opens SSH and RDP to the internet).
#
# With no rules, GCP blocks all ingress and allows all egress.

resource "google_compute_network" "main" {
  name                    = "${var.name}-vpc"
  auto_create_subnetworks = false # custom mode
  routing_mode            = "REGIONAL"
}

resource "google_compute_subnetwork" "main" {
  name          = "${var.name}-${var.region}"
  network       = google_compute_network.main.id
  region        = var.region
  ip_cidr_range = var.subnet_cidr

  # VMs can reach Google APIs (Storage, Secret Manager, ...) over Google's network,
  # and still could if they lost their external IP
  private_ip_google_access = true
}
