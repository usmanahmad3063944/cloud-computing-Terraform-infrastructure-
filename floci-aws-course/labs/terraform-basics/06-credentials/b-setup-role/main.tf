# Lab 06b (advanced, step 1 of 2): create a READ-ONLY role that the next folder will assume.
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
  endpoints {
    iam = "http://localhost:4566"
    ssm = "http://localhost:4566"
    sts = "http://localhost:4566"
  }
}

data "aws_caller_identity" "me" {}

# Who may assume the role: principals in this account.
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.me.account_id}:root"]
    }
  }
}

# What the role may do: READ parameters under /tf-lab06/, nothing else.
data "aws_iam_policy_document" "read_only" {
  statement {
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = ["arn:aws:ssm:us-east-1:${data.aws_caller_identity.me.account_id}:parameter/tf-lab06/*"]
  }
}

resource "aws_iam_role" "reader" {
  name               = "tf-lab06-reader"
  assume_role_policy = data.aws_iam_policy_document.trust.json
  tags               = { Lab = "06-credentials" }
}

resource "aws_iam_role_policy" "reader" {
  name   = "read-tf-lab06-parameters"
  role   = aws_iam_role.reader.id
  policy = data.aws_iam_policy_document.read_only.json
}

resource "aws_ssm_parameter" "plan" {
  name  = "/tf-lab06/release-plan"
  type  = "String"
  value = "v2 ships on Friday"
  tags  = { Lab = "06-credentials" }
}

output "reader_role_arn" {
  value = aws_iam_role.reader.arn
}
