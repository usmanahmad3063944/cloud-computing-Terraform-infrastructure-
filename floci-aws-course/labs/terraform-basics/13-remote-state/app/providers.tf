# Terraform and provider settings (explained in chapters 3 and 5). Same as in the other labs.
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
  region                  = "us-east-1"
  profile                 = "floci"
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  s3_use_path_style       = true

  endpoints {
    dynamodb       = "http://localhost:4566"
    ec2            = "http://localhost:4566"
    iam            = "http://localhost:4566"
    logs           = "http://localhost:4566"
    s3             = "http://localhost:4566"
    s3control      = "http://localhost.floci.io:4566"
    sns            = "http://localhost:4566"
    sqs            = "http://localhost:4566"
    secretsmanager = "http://localhost:4566"
    ssm            = "http://localhost:4566"
    sts            = "http://localhost:4566"
  }

  # Tags added to EVERY resource this provider creates (chapter 5).
  default_tags {
    tags = {
      Course    = "terraform-basics"
      ManagedBy = "terraform"
    }
  }
}
