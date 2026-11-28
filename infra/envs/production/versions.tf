terraform {
  required_version = ">= 1.9"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Versioned bucket, created by hand once (not managed by Terraform). The "infra"
  # prefix predates envs/: kept so the existing state stays where it is.
  backend "gcs" {
    bucket = "arched-catwalk-516022-d2-tfstate"
    prefix = "infra"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
