# Remote state: keep this environment's state in the bucket made by bootstrap/.
# A backend block cannot use variables or locals (Terraform reads it before anything else),
# so every value is written out in full.

terraform {
  backend "s3" {
    bucket  = "floci-course-tfstate"         # made by bootstrap/
    key     = "envs/local/terraform.tfstate" # path of the state file in the bucket: one per environment
    region  = "us-east-1"
    profile = "floci"

    encrypt      = true # encrypt the state file at rest
    use_lockfile = true # lock with a "<key>.tflock" object while a command runs

    # The backend has its own connection settings, separate from the provider's.
    endpoints = {
      s3  = "http://localhost:4566"
      sts = "http://localhost:4566"
    }
    use_path_style          = true
    skip_metadata_api_check = true
  }
}
