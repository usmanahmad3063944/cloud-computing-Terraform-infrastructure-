# Bootstrap: creates the S3 bucket that holds the Terraform state of envs/local.
# This folder is its own Terraform project with its OWN state, which stays local
# (bootstrap/terraform.tfstate). It can't keep its state in the bucket it is creating.
# Run it once, before the first `terraform init` in envs/local.

terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
  # Local "floci" profile: dummy keys plus endpoint_url = http://localhost:4566 (chapter 0).
  profile = "floci"
  # Safety lock: refuse to run against any account except Floci's.
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  # Path-style S3 URLs, because <bucket>.localhost doesn't resolve on Windows (chapter 5).
  s3_use_path_style = true

  endpoints {
    s3        = "http://localhost:4566"
    s3control = "http://localhost.floci.io:4566" # bucket tags (chapter 5)
    sts       = "http://localhost:4566"
  }

  default_tags {
    tags = {
      Project   = "floci-aws-course"
      ManagedBy = "terraform"
    }
  }
}
