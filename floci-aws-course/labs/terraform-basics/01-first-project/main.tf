# Lab 01: your first Terraform project.
# Everything is in ONE file on purpose. Lab 03 shows how real projects split it into several files.
#
# Commands (chapter 1), run in this folder:
#   terraform init                     download the AWS provider
#   terraform plan                     preview the changes
#   terraform apply                    make the changes; type "yes" when asked
#   terraform apply -auto-approve      same, without asking (read the plan first!)
#   terraform destroy                  delete everything; type "yes" when asked
#   terraform destroy -auto-approve    same, without asking

# 1. The terraform block: settings for Terraform itself.
terraform {
  # Which Terraform versions may run this code. "~> 1.17.0" means 1.17.x only.
  required_version = "~> 1.17.0"

  # Which providers (plugins) this project needs, and where to download them from.
  required_providers {
    aws = {
      source  = "hashicorp/aws" # registry.terraform.io/hashicorp/aws
      version = "6.74.0"        # exact version the course was tested with
    }
  }
}

# 2. The provider block: HOW to talk to AWS. Here: to Floci on your laptop.
provider "aws" {
  region  = "us-east-1"
  profile = "floci" # dummy keys (test/test) from C:\Users\<you>\.aws, set up in chapter 0

  # Safety lock: refuse to run against any account except Floci's 000000000000.
  allowed_account_ids = ["000000000000"]

  # There is no EC2 metadata service on a laptop; don't look for one.
  skip_metadata_api_check = true

  # Address buckets as http://localhost:4566/<bucket> (bucket subdomains of localhost don't work on Windows).
  s3_use_path_style = true

  # Send these AWS services to Floci instead of *.amazonaws.com.
  endpoints {
    s3        = "http://localhost:4566"
    s3control = "http://localhost.floci.io:4566" # bucket tags; explained in chapter 5
    sts       = "http://localhost:4566"
  }
}

# 3. A resource block: something Terraform creates and manages. Here: an S3 bucket.
resource "aws_s3_bucket" "notes" {
  bucket = "tf-lab01-notes"

  tags = {
    Lab = "01-first-project"
  }
}

# A file inside the bucket. Its content is written right here in the code.
resource "aws_s3_object" "hello" {
  bucket       = aws_s3_bucket.notes.id # reference: "the id of the bucket above"
  key          = "hello.txt"
  content      = "Hello from Terraform and Floci!"
  content_type = "text/plain"
}

# 4. An output block: a value Terraform prints after apply.
output "bucket_name" {
  value = aws_s3_bucket.notes.bucket
}
