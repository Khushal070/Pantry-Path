variable "project_id" {
  type = string
}

variable "github_repository" {
  type        = string
  description = "owner/name of the GitHub repository allowed to deploy"
}

variable "vm_instance_name" {
  type        = string
  description = "The VM the deploy account may SSH to"
}

variable "vm_zone" {
  type = string
}

variable "vm_service_account_name" {
  type        = string
  description = "Full resource name of the VM's service account (OS Login needs actAs on it)"
}
