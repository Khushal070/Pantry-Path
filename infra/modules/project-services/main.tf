# Enables the project's APIs. disable_on_destroy = false: removing one from the list (or
# destroying) leaves the API on, since turning one off can break resources Terraform
# doesn't manage.

resource "google_project_service" "enabled" {
  for_each           = toset(var.services)
  service            = each.value
  disable_on_destroy = false
}
