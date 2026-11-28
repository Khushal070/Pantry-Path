variable "project_id" {
  type        = string
  description = "GCP project (set in terraform.tfvars or TF_VAR_project_id)"
}

variable "region" {
  type    = string
  default = "us-east1"
}

variable "zone" {
  type    = string
  default = "us-east1-b"
}

variable "subnet_cidr" {
  type        = string
  default     = "10.10.0.0/24" # 252 usable addresses in var.region
  description = "IP range of the main subnet"
}

variable "airflow_vm_machine_type" {
  type        = string
  default     = "e2-standard-2" # 2 vCPU, 8 GB: the pipeline is tested with 8 GB for Docker
  description = "Machine type for the Airflow VM"
}

variable "airflow_data_disk_gb" {
  type        = number
  default     = 10
  description = "Size of the Airflow VM's persistent data disk (can grow later, not shrink)"
}

variable "github_repository" {
  type        = string
  default     = "Khushal070/Pantry-Path"
  description = "owner/name of the GitHub repository allowed to deploy"
}
