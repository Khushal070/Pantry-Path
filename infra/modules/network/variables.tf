variable "name" {
  type        = string
  description = "Prefix for the network's resources: <name>-vpc, <name>-<region>"
}

variable "region" {
  type        = string
  description = "Region of the subnet"
}

variable "subnet_cidr" {
  type        = string
  description = "IP range of the subnet, e.g. 10.10.0.0/24"
}
