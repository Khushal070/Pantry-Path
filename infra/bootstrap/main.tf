# One-time: the GCS bucket that holds Terraform state for the main root (infra/).
# Its own state stays local (bootstrap/terraform.tfstate, gitignored): it manages one
# bucket, and keeping it out of the bucket it creates avoids a chicken-and-egg problem.
#
#   cd infra/bootstrap
#   terraform init && terraform apply -var project_id=<project>

terraform {
  required_version = ">= 1.9"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }
}

variable "project_id" {
  type        = string
  description = "GCP project that holds the state bucket"
}

variable "region" {
  type    = string
  default = "us-east1"
}

provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_project_service" "storage" {
  service            = "storage.googleapis.com"
  disable_on_destroy = false
}

resource "google_storage_bucket" "tfstate" {
  name                        = "${var.project_id}-tfstate"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  # Every state write is a new object version: keep the last 10 to recover from a bad apply
  versioning {
    enabled = true
  }
  lifecycle_rule {
    condition {
      num_newer_versions = 10
      with_state         = "ARCHIVED"
    }
    action {
      type = "Delete"
    }
  }

  depends_on = [google_project_service.storage]
}

output "state_bucket" {
  value       = google_storage_bucket.tfstate.name
  description = "Pass to infra/: terraform init -backend-config=\"bucket=<this>\""
}
