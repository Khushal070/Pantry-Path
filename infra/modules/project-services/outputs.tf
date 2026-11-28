output "services" {
  value       = sort([for s in google_project_service.enabled : s.service])
  description = "The enabled APIs (depend on this module to wait for them)"
}
