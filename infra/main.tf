# Who Terraform runs as and which project it targets: `terraform plan` prints these, a
# quick check that the right credentials are in use before anything changes.
data "google_project" "this" {}

data "google_client_openid_userinfo" "me" {}

output "project" {
  value = {
    id     = data.google_project.this.project_id
    number = data.google_project.this.number
  }
}

output "terraform_identity" {
  value = data.google_client_openid_userinfo.me.email
}
