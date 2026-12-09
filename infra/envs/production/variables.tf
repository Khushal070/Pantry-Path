variable "project_id" {
  type        = string
  default     = "arched-catwalk-516022-d2"
  description = "GCP project of the production environment"
}

variable "stopped" {
  type        = bool
  default     = false
  description = "true stops the Airflow VM (nearly all the cost); its disks and data stay"
}

variable "model_min_instances" {
  type        = number
  default     = 1
  description = "Model server instances kept warm, so a chat never waits for a cold start; teardown's stop sets 0"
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

variable "app_mode" {
  type        = string
  default     = "live"
  description = "The app's mode, demo or live. Production: live: real stores and the model server (module.model_runtime)"
}

variable "app_user_agent" {
  type        = string
  default     = ""
  description = "User agent the app sends to Open Food Facts and Nominatim; empty for the default"
}

# ---- The hosted LLM: Claude (docs/deployment.md, "A hosted LLM") ----
# Claude (Anthropic) is the project's hosted LLM. app_llm_api_key_secret turns on "Ask a
# stronger model"; app_a1/a2/a3_model = "api" run A1 (reads the chat), A2 (a dish's
# ingredients and the guided dish plan) and A3 (the shopping list) on it instead of the
# model server, which is much slower on Cloud Run's CPUs. Production runs all three on the
# model server ("local"); only "Ask a stronger model" uses Claude.

variable "app_llm_api_key_secret" {
  type        = string
  default     = "llm-api-key"
  description = "Secret Manager secret with the hosted LLM's API key (made by hand first, e.g. llm-api-key); empty: none"
}

variable "app_llm_provider" {
  type        = string
  default     = "anthropic"
  description = "anthropic: Claude is the project's hosted LLM"
  validation {
    condition     = var.app_llm_provider == "anthropic"
    error_message = "app_llm_provider must be anthropic: the project uses Claude."
  }
}

variable "app_llm_model" {
  type        = string
  default     = "claude-haiku-5-5"
  description = "The Claude model, e.g. claude-haiku-5-5; empty uses the data pipeline's default (claude-opus-5-5)"
}

variable "app_a1_model" {
  type        = string
  default     = "local"
  description = "local: A1 (reads the chat) on the model server; api: on the hosted LLM (needs app_llm_api_key_secret)"
}

variable "app_a2_model" {
  type        = string
  default     = "local"
  description = "local: A2 and the guided dish plan on the model server; api: on the hosted LLM (needs app_llm_api_key_secret)"
}

variable "app_a3_model" {
  type        = string
  default     = "local"
  description = "local: A3 on the model server; api: A3 on the hosted LLM (needs app_llm_api_key_secret)"
}
