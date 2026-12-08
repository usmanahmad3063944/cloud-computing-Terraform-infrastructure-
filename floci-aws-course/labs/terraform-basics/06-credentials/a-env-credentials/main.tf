# Lab 06a: WHERE does the provider get its credentials?
# This provider block has NO profile and NO keys. The provider looks, in this order:
#   1. arguments in the provider block (profile, access_key/secret_key, assume_role ...)
#   2. environment variables (AWS_ACCESS_KEY_ID + AWS_SECRET_ACCESS_KEY, AWS_PROFILE)
#   3. the shared files ~/.aws/credentials and ~/.aws/config ([default] if nothing else is named)
# The chapter has you change the environment and watch the result.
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

  # Safety net: refuse to work in any account except Floci's.
  allowed_account_ids = ["000000000000"]

  skip_metadata_api_check = true
  endpoints {
    ssm = "http://localhost:4566"
    sts = "http://localhost:4566"
  }

  # NEVER do this (keys end up in Git, in screenshots, in chat):
  #   access_key = "AKIA...."
  #   secret_key = "...."
}

data "aws_caller_identity" "me" {}

resource "aws_ssm_parameter" "who_applied" {
  name  = "/tf-lab06/who-applied"
  type  = "String"
  value = data.aws_caller_identity.me.arn
  tags  = { Lab = "06-credentials" }
}

output "account_id" {
  value = data.aws_caller_identity.me.account_id
}

output "caller_arn" {
  value = data.aws_caller_identity.me.arn
}
