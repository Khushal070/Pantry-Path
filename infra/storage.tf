# DVC remote for the data pipeline, one prefix per environment:
#   gs://<project>-dvc/production/dvcstore   the Airflow VM pushes here
#   gs://<project>-dvc/staging/dvcstore
#
# GCS has no real folders: a prefix is just the start of object names. Writes can be
# limited to one prefix with an IAM condition, but listing is bucket-wide, so every
# reader sees both prefixes. Use two buckets if they ever need full isolation.

locals {
  dvc_environments = ["production", "staging"]
}

resource "google_storage_bucket" "dvc" {
  name                        = "${var.project_id}-dvc"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  # No object versioning: DVC stores each file under its content hash and never
  # overwrites one. GCS soft delete (7 days by default) still covers accidental deletes.

  lifecycle {
    prevent_destroy = true # Terraform refuses to delete it: it holds every data version
  }
  depends_on = [google_project_service.enabled]
}

# The VM reads the whole bucket (DVC lists the remote to see what's already pushed)...
resource "google_storage_bucket_iam_member" "airflow_vm_dvc_read" {
  bucket = google_storage_bucket.dvc.name
  role   = "roles/storage.objectViewer"
  member = google_service_account.airflow_vm.member
}

# ...and writes only under production/
resource "google_storage_bucket_iam_member" "airflow_vm_dvc_write_production" {
  bucket = google_storage_bucket.dvc.name
  role   = "roles/storage.objectCreator"
  member = google_service_account.airflow_vm.member
  condition {
    title       = "production-prefix-only"
    description = "Create objects under production/ only"
    expression  = "resource.name.startsWith(\"projects/_/buckets/${google_storage_bucket.dvc.name}/objects/production/\")"
  }
}

output "dvc_remotes" {
  value = { for env in local.dvc_environments : env => "gs://${google_storage_bucket.dvc.name}/${env}/dvcstore" }
}
