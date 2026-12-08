# Terraform settings and the AWS provider, pointed at Floci instead of real AWS.

terraform {
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
}

locals {
  # Floci's single API endpoint. Every AWS service listens on this one URL.
  floci_endpoint = "http://localhost:4566"
}

provider "aws" {
  region = "us-east-1"

  # The "floci" profile from chapter 0: dummy keys (test/test) and endpoint_url = http://localhost:4566.
  # That endpoint_url is a safety net: a service missing from the endpoints block still goes to Floci.
  profile = "floci"

  # Safety lock: stop if the credentials belong to any account other than Floci's 000000000000.
  allowed_account_ids = ["000000000000"]

  # There is no EC2 metadata service on a laptop; don't look for one.
  skip_metadata_api_check = true

  # http://localhost:4566/<bucket>, because bucket subdomains of localhost don't resolve on Windows.
  s3_use_path_style = true

  # Every service Part 2 uses, sent to Floci. Add a line here before using a new service.
  endpoints {
    ec2   = local.floci_endpoint # VPC, subnets, security groups, NACLs, EC2 (chapters 15-19, 24)
    ecr   = local.floci_endpoint # container registry (16)
    ecs   = local.floci_endpoint # clusters, task definitions, services (17-19)
    efs   = local.floci_endpoint # file system for the database files (17)
    elbv2 = local.floci_endpoint # Application Load Balancer (18)
    iam   = local.floci_endpoint # roles and policies (14)
    logs  = local.floci_endpoint # CloudWatch Logs (17, 19)
    s3    = local.floci_endpoint # buckets (13)
    # Bucket tags go through S3 Control, which needs this special address (chapter 5).
    s3control        = "http://localhost.floci.io:4566"
    secretsmanager   = local.floci_endpoint # random password generator (17)
    servicediscovery = local.floci_endpoint # Cloud Map: db.todo.local (17)
    ssm              = local.floci_endpoint # Parameter Store, Run Command (17, 20)
    sts              = local.floci_endpoint # identity check for allowed_account_ids
  }

  # Tags added to every resource, so you can spot what this project made.
  default_tags {
    tags = {
      Project   = "floci-aws-course"
      ManagedBy = "terraform"
    }
  }
}
