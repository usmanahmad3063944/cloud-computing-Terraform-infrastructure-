# main.tf: the resources. Bigger projects split this further (network.tf, storage.tf, ...).
# Terraform reads ALL .tf files in this folder as one configuration: file names and order don't matter.

# A bucket for application logs. UI: Storage
resource "aws_s3_bucket" "logs" {
  bucket = "tf-lab03-app-logs"
  tags   = { Lab = "03-file-structure" }
}

# Keep old versions of every file (separate resource in AWS provider v4+).
resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

# A CloudWatch log group. UI: CloudWatch Logs
resource "aws_cloudwatch_log_group" "app" {
  name              = "/tf-lab03/app"
  retention_in_days = 7
  tags              = { Lab = "03-file-structure" }
}
