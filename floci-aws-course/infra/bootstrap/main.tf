# The Terraform state bucket.

variable "state_bucket_name" {
  description = "Name of the bucket that stores Terraform state"
  type        = string
  default     = "floci-course-tfstate"
}

resource "aws_s3_bucket" "state" {
  bucket = var.state_bucket_name

  # Protect the state: `terraform destroy` in this folder stops with an error instead of deleting
  # the bucket (and with it the record of everything Terraform built).
  lifecycle {
    prevent_destroy = true
  }

  tags = { Name = var.state_bucket_name, Purpose = "terraform-state" }
}

# Keep every old version of the state file, so a bad apply or an accidental delete can be undone.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt state files at rest (state can contain passwords and other secrets).
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      # AES256 = S3-managed keys (SSE-S3). Free, no KMS key to manage.
      sse_algorithm = "AES256"
    }
  }
}

# Never allow public access to the state bucket, whatever ACLs or policies are added later.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  description = "The bucket envs/local/backend.tf points at"
  value       = aws_s3_bucket.state.bucket
}
