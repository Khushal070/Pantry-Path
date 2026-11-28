variable "name" {
  type        = string
  description = "Bucket name (global)"
}

variable "location" {
  type = string
}

variable "environments" {
  type        = list(string)
  description = "One prefix per environment: gs://<name>/<env>/dvcstore"
}

variable "readers" {
  type        = map(string)
  default     = {}
  description = "IAM members that read the whole bucket, by a fixed key"
}

variable "prefix_writers" {
  type = map(object({
    member = string
    prefix = string
  }))
  default     = {}
  description = "IAM members that create objects under one prefix, by a fixed key"
}
