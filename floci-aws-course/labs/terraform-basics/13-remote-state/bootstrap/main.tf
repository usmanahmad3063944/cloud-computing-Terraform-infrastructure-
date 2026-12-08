# Lab 13, step 1: the bucket that will hold the app's state. This small project keeps ITS OWN state
# locally (bootstrap/terraform.tfstate): it can't store its state in a bucket that doesn't exist yet.

resource "aws_s3_bucket" "state" {
  bucket = "tf-lab13-state"

  # Lab only: lets `terraform destroy` delete the bucket with the state files in it.
  # A real state bucket uses lifecycle { prevent_destroy = true } instead (chapter 4.5, Part 2).
  force_destroy = true

  tags = { Lab = "13-remote-state", Purpose = "terraform-state" }
}

# Keep every old version of the state file: a bad apply or a deleted file can be undone.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt state files at rest: state can contain secrets.
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Never public, whatever policies are added later.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}
