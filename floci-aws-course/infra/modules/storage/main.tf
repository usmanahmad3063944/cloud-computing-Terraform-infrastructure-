# Storage module: the S3 bucket that holds todo attachments (images and PDFs users upload).
# The backend task uploads and downloads files through the S3 API. Users never get direct
# bucket access, so the bucket stays fully private.
# A small module can keep its variables, resources and outputs in one file.

variable "bucket_name" {
  description = "Name of the attachments bucket"
  type        = string
}

variable "force_destroy" {
  description = "Let `terraform destroy` delete the bucket even if it still has files. True for a classroom, false in production."
  type        = bool
  default     = false
}

resource "aws_s3_bucket" "attachments" {
  bucket        = var.bucket_name
  force_destroy = var.force_destroy
  tags          = { Name = var.bucket_name, Purpose = "todo-attachments" }
}

# Keep old versions: if a user overwrites or deletes a file by mistake, it can be restored.
resource "aws_s3_bucket_versioning" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt every file at rest with S3-managed keys (SSE-S3, AES256).
resource "aws_s3_bucket_server_side_encryption_configuration" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# The bucket owner owns every object, and ACLs are switched off. Access is controlled only by
# IAM and bucket policies (the AWS default for new buckets since 2023).
resource "aws_s3_bucket_ownership_controls" "attachments" {
  bucket = aws_s3_bucket.attachments.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Block every kind of public access:
#   block_public_acls       - refuse requests that add public ACLs
#   ignore_public_acls      - ignore any public ACLs that already exist
#   block_public_policy     - refuse bucket policies that grant public access
#   restrict_public_buckets - only AWS principals of this account may access, even with a public policy
resource "aws_s3_bucket_public_access_block" "attachments" {
  bucket                  = aws_s3_bucket.attachments.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

output "bucket_name" {
  description = "Name of the attachments bucket"
  value       = aws_s3_bucket.attachments.bucket
}

output "bucket_arn" {
  description = "ARN of the attachments bucket (used in IAM policies, chapter 18)"
  value       = aws_s3_bucket.attachments.arn
}
