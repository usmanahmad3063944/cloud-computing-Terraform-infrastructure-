# Lab 06c (advanced, step 2 of 2): the provider ASSUMES the read-only role from 06b.
# Your profile only supplies the starting credentials; every API call then runs as the role.
terraform {
  required_version = "~> 1.17.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}

variable "role_arn" {
  description = "ARN of the role to assume (output reader_role_arn of 06b)"
  type        = string
  default     = "arn:aws:iam::000000000000:role/tf-lab06-reader"
}

variable "try_to_write" {
  description = "Set to true to try creating a parameter with the read-only role"
  type        = bool
  default     = false
}

provider "aws" {
  region                  = "us-east-1"
  profile                 = "floci"
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  endpoints {
    ssm = "http://localhost:4566"
    sts = "http://localhost:4566"
  }

  assume_role {
    role_arn     = var.role_arn
    session_name = "terraform-lab06"
  }
}

data "aws_caller_identity" "me" {}

# Allowed by the role's policy.
data "aws_ssm_parameter" "plan" {
  name = "/tf-lab06/release-plan"
}

# NOT allowed by the role's policy (only Get is). Turned on with -var try_to_write=true
resource "aws_ssm_parameter" "sneaky" {
  count = var.try_to_write ? 1 : 0

  name  = "/tf-lab06/written-by-reader"
  type  = "String"
  value = "this should be refused"
}

output "caller_arn" {
  value = data.aws_caller_identity.me.arn
}

output "release_plan" {
  value = nonsensitive(data.aws_ssm_parameter.plan.value)
}
