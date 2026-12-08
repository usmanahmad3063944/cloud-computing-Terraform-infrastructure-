# Chapter 17: A private bucket for uploads

Your folder: `labs/todo-app` → new module `modules/storage`

## About this lab

**Purpose:** users of the todo app can attach images and PDFs to their todos. The backend keeps those files in S3. Here you create that bucket the way production buckets should be: **private**, **encrypted** and **versioned**. Then you prove that nobody outside can read it.

**AWS services and terms in this lab**

| Service / term | What it is | Why it's in this lab |
|---|---|---|
| **S3 bucket** | A container for files (chapter 1). | `todo-attachments`. |
| **Versioning** | S3 keeps every old version of a file when it is overwritten or deleted. | An accidental delete can be undone. |
| **SSE-S3** | **Server-Side Encryption** with S3-managed keys (`AES256`): S3 encrypts every file on disk, for free. | Every upload is encrypted at rest. |
| **Object Ownership** | Who owns uploaded files. `BucketOwnerEnforced` = the bucket owner owns all of them and **ACLs** (old per-file permissions) are switched off. | Access is controlled by IAM only (chapter 18). |
| **Block Public Access** | Four switches that stop a bucket from ever being made public, by an ACL or a bucket policy. | All four on. |

**What you build:** a module with 5 resources: the bucket and its versioning, encryption, ownership and public-access settings.

**What you'll be able to do by the end:**

- Create a bucket with the settings AWS recommends for private data.
- Explain the four Block Public Access switches.
- Prove with `curl` that an anonymous request is refused, and that a public policy is rejected.
- Use a module output (the bucket's ARN) as input for another module (next chapter).

## 17.1 Who reads this bucket

```
browser ──upload──▶ ALB ──▶ backend task ──PutObject──▶ todo-attachments
browser ◀─download── ALB ◀── backend task ◀─GetObject── todo-attachments
```

The browser **never** talks to S3 directly. The backend checks that the user owns the todo, then reads or writes the file. So the bucket can be completely private: only the backend's IAM role (chapter 18) needs access.

## 17.2 The module

```powershell
New-Item -ItemType Directory ..\..\modules\storage -Force | Out-Null
```

(Run it in `labs\todo-app\envs\local`.)

**New file** `modules/storage/main.tf`:

```hcl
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
```

Why are versioning, encryption and the rest **separate resources** and not arguments of `aws_s3_bucket`? AWS provider 4 split them out, so each setting can be changed (and shown in a plan) on its own. Each one points at the bucket with `bucket = aws_s3_bucket.attachments.id`.

**Add to** `envs/local/main.tf`:

```hcl
# Chapter 17: S3 bucket for todo attachments. (The Terraform state bucket lives in bootstrap/.)
module "storage" {
  source = "../../modules/storage"

  bucket_name = "${var.name}-attachments"
  # Classroom setting: let `terraform destroy` remove the bucket with its files (chapter 25).
  force_destroy = true
}
```

**Add to** `envs/local/outputs.tf`:

```hcl
output "attachments_bucket" {
  description = "Name of the S3 bucket for todo attachments"
  value       = module.storage.bucket_name
}
```

## 17.3 Run it

```powershell
terraform init
terraform apply
```

```
  # module.storage.aws_s3_bucket.attachments will be created
  # module.storage.aws_s3_bucket_ownership_controls.attachments will be created
  # module.storage.aws_s3_bucket_public_access_block.attachments will be created
  # module.storage.aws_s3_bucket_server_side_encryption_configuration.attachments will be created
  # module.storage.aws_s3_bucket_versioning.attachments will be created
...
module.storage.aws_s3_bucket.attachments: Creating...
module.storage.aws_s3_bucket.attachments: Creation complete after 0s [id=todo-attachments]
...
Apply complete! Resources: 5 added, 0 changed, 0 destroyed.

Outputs:

attachments_bucket = "todo-attachments"
...
```

**UI:** **Storage** → `todo-attachments`. Versioning is **Enabled** and the tags show `Purpose = todo-attachments` plus the two default tags from the provider.

## 17.4 Prove it is private

Put a file in it, as you (the account's root, allowed everything):

```powershell
Set-Content $env:TEMP\note.txt "private note"
aws s3 cp $env:TEMP\note.txt s3://todo-attachments/test/note.txt
aws s3 cp s3://todo-attachments/test/note.txt -
```

```
upload: C:\Users\you\AppData\Local\Temp\note.txt to s3://todo-attachments/test/note.txt
private note
```

Now ask for it the way a stranger on the internet would: a plain HTTP request with **no** credentials. `curl.exe` (built into Windows) does exactly that:

```powershell
curl.exe -s -w "`nHTTP %{http_code}`n" http://localhost:4566/todo-attachments/test/note.txt
```

```
<?xml version="1.0" encoding="UTF-8"?><Error><Code>AccessDenied</Code><Message>Access Denied</Message><Resource>/todo-attachments/test/note.txt</Resource>...</Error>
HTTP 403
```

**403 Forbidden**: S3 refuses anonymous requests.

**Try it:** make the bucket public with a bucket policy that lets anyone (`"Principal": "*"`) read every file:

```powershell
'{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":"*","Action":"s3:GetObject","Resource":"arn:aws:s3:::todo-attachments/*"}]}' | Set-Content -Encoding ascii $env:TEMP\public.json
aws s3api put-bucket-policy --bucket todo-attachments --policy file://$env:TEMP\public.json
```

```
aws: [ERROR]: An error occurred (AccessDenied) when calling the PutBucketPolicy operation: Access Denied
```

`block_public_policy = true` refused it. (Real AWS adds the reason to the message: `public policies are blocked by the BlockPublicPolicy block public access setting`.) On real AWS this switch is what stops the classic "someone made the bucket public by mistake" leak.

Clean up the test file (versioning keeps an old version of it; `force_destroy` removes everything at the end):

```powershell
aws s3 rm s3://todo-attachments/test/note.txt
```

**Floci note:** Floci checks who is calling S3 only because the course turns it on (`FLOCI_SERVICES_S3_ENFORCE_AUTH` in `floci/compose.yaml`). Without it, Floci lets **any** request read any bucket. Real AWS always checks.

## 17.5 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `BucketAlreadyExists` | Bucket names are global. On real AWS someone else may own `todo-attachments` | On AWS, add something unique (e.g. your account ID) to the name |
| `BucketNotEmpty` on destroy | The bucket still holds files and `force_destroy` is false | Empty it first, or set `force_destroy = true` (classroom only) |
| `curl` returns `200` and the file | Floci runs without `FLOCI_SERVICES_S3_ENFORCE_AUTH` | Use the course's `floci/compose.yaml` and recreate Floci |

Next: [Chapter 18: IAM roles for the containers](18-iam.md).
