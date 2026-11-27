variable "project_id" {
  type        = string
  description = "GCP project for Pantry Path (set in terraform.tfvars or TF_VAR_project_id)"
}

variable "region" {
  type        = string
  default     = "us-east1"
  description = "Default region for regional resources (Cloud Run, Artifact Registry, buckets)"
}
