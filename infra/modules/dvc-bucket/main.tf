# DVC remote: one bucket, one prefix per environment (<prefix>/dvcstore).
#
# GCS has no real folders: a prefix is just the start of object names. Writes can be
# limited to one prefix with an IAM condition, but listing is bucket-wide, so every
# reader sees every prefix. Use separate buckets if environments need full isolation.

resource "google_storage_bucket" "dvc" {
  name                        = var.name
  location                    = var.location
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  # No object versioning: DVC stores each file under its content hash and never
  # overwrites one. GCS soft delete (7 days by default) still covers accidental deletes.

  lifecycle {
    prevent_destroy = true # Terraform refuses to delete it: it holds every data version
  }
}

# Readers see the whole bucket (DVC lists the remote to see what's already pushed)
resource "google_storage_bucket_iam_member" "reader" {
  for_each = var.readers
  bucket   = google_storage_bucket.dvc.name
  role     = "roles/storage.objectViewer"
  member   = each.value
}

# Writers create objects under one prefix only
resource "google_storage_bucket_iam_member" "prefix_writer" {
  for_each = var.prefix_writers
  bucket   = google_storage_bucket.dvc.name
  role     = "roles/storage.objectCreator"
  member   = each.value.member
  condition {
    title       = "${each.value.prefix}-prefix-only"
    description = "Create objects under ${each.value.prefix}/ only"
    expression  = "resource.name.startsWith(\"projects/_/buckets/${google_storage_bucket.dvc.name}/objects/${each.value.prefix}/\")"
  }
}
