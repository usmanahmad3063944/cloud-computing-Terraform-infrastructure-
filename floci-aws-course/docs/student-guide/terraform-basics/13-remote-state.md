# Chapter 13: Remote state and secrets

Lab folder: `labs/terraform-basics/13-remote-state` (`bootstrap/` and `app/`)

## About this lab

**Purpose:** until now, every lab kept its state in a `terraform.tfstate` file on your laptop. Teams can't work like that. This chapter moves state into an **S3 bucket** with **versioning**, **encryption** and **locking**, the setup Part 2 uses. It also answers a question from chapters 7 and 10: if `sensitive` doesn't keep secrets out of the state file, what does?

**AWS services in this lab**

| Service | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **S3** | **Simple Storage Service** | Object storage (chapter 1). | Bucket `tf-lab13-state` holds the app's state file, its old versions and its lock. |
| **SQS** | **Simple Queue Service** | A message queue (chapter 2). | `tf-lab13-jobs`. Floci takes about 20 seconds to create a queue: long enough to watch a lock. |
| **SSM Parameter Store** | **Systems Manager** | Settings and secrets (chapter 2). | Two secrets: one saved the usual way, one with a **write-only** argument. |
| **Secrets Manager** | | Stores and generates secrets. | Generates a random password through an **ephemeral** resource. Nothing is stored in Secrets Manager. |

**What you build:** a state bucket (4 resources, in `bootstrap/`), and a small project (3 resources, in `app/`) whose state moves into that bucket.

**What you'll be able to do by the end:**

- Explain why teams keep state remotely, and what versioning, encryption and locking add.
- Create a state bucket with a separate bootstrap project, and point a project at it with a `backend "s3"` block.
- Move existing local state into the bucket with `terraform init -migrate-state`.
- Recognise a state-lock error and know what to do about it.
- Keep a secret out of the state with an `ephemeral` resource and a write-only (`_wo`) argument.

## 13.1 Why state leaves the laptop

The state file (chapter 1) is Terraform's memory of what it built. On one laptop it has three problems:

1. **One copy.** A broken disk or a deleted folder, and Terraform forgets everything. The next `apply` would try to create it all again.
2. **No sharing.** A teammate on another laptop has no idea what exists.
3. **No lock.** Two `apply` runs at the same time can corrupt it.

A **backend** stores the state somewhere else. On AWS that is usually an S3 bucket with:

- **versioning:** every old version of the state is kept, so a bad change can be rolled back;
- **encryption and no public access:** state can contain secrets (chapter 10.6);
- **a lock file:** while a command runs, Terraform keeps a small `<key>.tflock` object next to the state. S3 only creates it if it doesn't exist yet, so a second run has to wait. (Older guides use a DynamoDB table for the lock. Terraform 1.17 marks that as deprecated.)

**The chicken and the egg:** the bucket must exist before Terraform can keep state in it, and you want Terraform to create the bucket. The usual answer is a tiny separate project, **bootstrap**, that creates the bucket and keeps its own state locally. You run it once.

## 13.2 Step 1: the state bucket

`bootstrap/main.tf`:

```hcl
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
```

```powershell
cd labs\terraform-basics\13-remote-state\bootstrap
terraform init
terraform apply
```

```
Plan: 4 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 4 added, 0 changed, 0 destroyed.

Outputs:

state_bucket = "tf-lab13-state"
```

**UI:** **Storage** → `tf-lab13-state`: versioning enabled, encryption AES256, all four public-access blocks on.

## 13.3 Step 2: a project with local state

`app/main.tf` has a queue and two secrets (13.6 explains them). It has no backend yet, so its state goes to a local file, as in every lab so far:

```powershell
cd ..\app
terraform init
terraform apply
```

```
Plan: 3 to add, 0 to change, 0 to destroy.
...
aws_ssm_parameter.secret_in_state: Creation complete after 0s [id=/tf-lab13/secret-in-state]
aws_ssm_parameter.secret_write_only: Creation complete after 0s [id=/tf-lab13/secret-write-only]
aws_sqs_queue.jobs: Creation complete after 26s [id=http://floci:4566/000000000000/tf-lab13-jobs]
Apply complete! Resources: 3 added, 0 changed, 0 destroyed.
```

`terraform.tfstate` now exists in `app\`, about 5.5 KB.

## 13.4 Step 3: move the state into the bucket

The backend is configured inside the `terraform` block. The lab has it ready in `backend.tf.off`:

```hcl
# Lab 13.4: rename this file to backend.tf, then run: terraform init -migrate-state
# A backend block can't use variables or locals (Terraform reads it before anything else),
# so every value is written out in full.

terraform {
  backend "s3" {
    bucket  = "tf-lab13-state"        # made by ../bootstrap
    key     = "app/terraform.tfstate" # path of the state file in the bucket: one per project
    region  = "us-east-1"
    profile = "floci"

    encrypt      = true # encrypt the state file at rest
    use_lockfile = true # lock with an "<key>.tflock" object while a command runs

    # The backend has its own connection settings, separate from the provider's.
    endpoints = {
      s3  = "http://localhost:4566"
      sts = "http://localhost:4566"
    }
    use_path_style          = true
    skip_metadata_api_check = true
  }
}
```

- `key` is the state file's path inside the bucket. One bucket can hold the state of many projects and environments, each under its own key. Part 2 uses `envs/local/terraform.tfstate`.
- The backend talks to S3 itself, with its **own** settings: the provider's `endpoints` don't apply to it.

```powershell
Rename-Item backend.tf.off backend.tf
terraform init -migrate-state
```

Terraform sees state in the old (local) backend and **asks whether to copy it** to the new one. Type `yes`. (In scripts, `-force-copy` answers yes for you.)

```
Initializing the backend...

Successfully configured the backend "s3"! Terraform will automatically
use this backend unless the backend configuration changes.
...
Terraform has been successfully initialized!
```

Check where the state is now:

```powershell
aws s3 ls s3://tf-lab13-state/app/
terraform state list
terraform plan
```

```
2026-11-29 09:07:03       5591 terraform.tfstate
aws_sqs_queue.jobs
aws_ssm_parameter.secret_in_state
aws_ssm_parameter.secret_write_only
No changes. Your infrastructure matches the configuration.
```

The same 5591 bytes are now in the bucket, and Terraform reads them from there. The local `terraform.tfstate` is **empty** (0 bytes). `terraform.tfstate.backup` still holds the old state, **secrets included**: once you're sure the migration worked, delete both local files:

```powershell
Remove-Item terraform.tfstate, terraform.tfstate.backup
```

## 13.5 The lock

Open a **second** PowerShell window (`. .\floci\env.ps1`, then `cd labs\terraform-basics\13-remote-state\app`). In the **first** window, start a slow change: replacing the queue takes Floci about 20 seconds:

```powershell
terraform apply "-replace=aws_sqs_queue.jobs"
```

Type `yes`, then quickly, in the **second** window:

```powershell
aws s3 ls s3://tf-lab13-state/app/
terraform plan
```

```
2026-11-29 09:07:03       5591 terraform.tfstate
2026-11-29 09:07:47        245 terraform.tfstate.tflock

Error: Error acquiring the state lock

Error message: operation error S3: PutObject, https response error
StatusCode: 412, ... api error PreconditionFailed: At least
one of the pre-conditions you specified did not hold
Lock Info:
  ID:        b60a3f15-0914-0e21-eaef-45105ec9ab83
  Path:      tf-lab13-state/app/terraform.tfstate
  Operation: OperationTypeApply
  Who:       <your-pc>\<you>@<your-pc>
  Version:   1.17.2
  Created:   2026-11-29 04:07:47.3611453 +0000 UTC

Terraform acquires a state lock to protect the state from being written
by multiple users at the same time. Please resolve the issue above and try
again.
```

- The first run holds `terraform.tfstate.tflock`. The second one tried to create the same object, S3 said "already exists" (`412 PreconditionFailed`), and Terraform stopped **before touching anything**.
- **Lock Info** says who holds the lock and since when: in a team, that's who to ask.
- When the first run finishes, the `.tflock` object is gone and the second window works again.
- To wait instead of failing: `terraform plan -lock-timeout=60s`.
- If a run crashed and left a lock behind (and you're **sure** nothing is running): `terraform force-unlock <ID>`.

## 13.6 Keeping secrets out of the state

Chapter 10.6 showed that a `sensitive` value is still written to the state in plain text. This app has two secrets, done two ways.

**The usual way:** the secret is an argument, so it is stored in the state.

```hcl
resource "aws_ssm_parameter" "secret_in_state" {
  name  = "/tf-lab13/secret-in-state"
  type  = "SecureString"
  value = "plain-text-in-state-123"
  tags  = { Lab = "13-remote-state" }
}
```

**The safe way:** an **ephemeral** resource makes the secret, and a **write-only** argument hands it to AWS.

```hcl
# An EPHEMERAL resource: its result exists only while Terraform runs and is never saved
# in the state or a plan file. This one asks Secrets Manager for a new random password.
ephemeral "aws_secretsmanager_random_password" "db" {
  password_length     = 24
  exclude_punctuation = true
}

# A WRITE-ONLY argument (value_wo): Terraform sends the value to AWS and forgets it.
# Because it can't compare old and new, it writes again only when value_wo_version changes.
resource "aws_ssm_parameter" "secret_write_only" {
  name             = "/tf-lab13/secret-write-only"
  type             = "SecureString"
  value_wo         = ephemeral.aws_secretsmanager_random_password.db.random_password
  value_wo_version = var.password_version
  tags             = { Lab = "13-remote-state" }
}
```

- `ephemeral` is a third kind of block, next to `resource` and `data`. In the apply output you saw it as `Opening...` and `Closing...`: it exists for the length of the run only.
- Arguments ending in `_wo` are **write-only**: they accept ephemeral values, and are never stored. Not every resource has them; check the provider docs (for example `aws_ssm_parameter` has `value_wo`, `aws_db_instance` has `password_wo`).

Look in the state, now in S3:

```powershell
aws s3 cp s3://tf-lab13-state/app/terraform.tfstate - | Select-String "plain-text-in-state-123"
$pw = aws ssm get-parameter --name /tf-lab13/secret-write-only --with-decryption --query Parameter.Value --output text
$pw.Length
aws s3 cp s3://tf-lab13-state/app/terraform.tfstate - | Select-String -SimpleMatch $pw
```

```
"value": "plain-text-in-state-123",
24
```

The first secret is in the state. The second one exists in SSM (24 characters, readable by whoever has access to the parameter) but appears **nowhere** in the state: the last command finds nothing. For that parameter the state only records `"has_value_wo": true`, `"value_wo": null` and `"value_wo_version": 1`.

**Rotate it:** a new version number makes Terraform write a new password:

```powershell
terraform apply "-var=password_version=2"
```

```
  ~ resource "aws_ssm_parameter" "secret_write_only" {
      ~ has_value_wo     = true -> (known after apply)
        id               = "/tf-lab13/secret-write-only"
      ~ value_wo_version = 1 -> 2
        # (12 unchanged attributes hidden)
    }

Plan: 0 to add, 1 to change, 0 to destroy.
...
Apply complete! Resources: 0 added, 1 changed, 0 destroyed.
```

Run `aws ssm get-parameter ... --with-decryption` again: a different password. Part 2 stores the database password exactly like this (chapter 21).

**Versioning at work:** that apply changed the state, so S3 kept the old version:

```powershell
aws s3api list-object-versions --bucket tf-lab13-state --prefix app/terraform.tfstate --query "Versions[?Key=='app/terraform.tfstate'].[VersionId,Size,LastModified,IsLatest]" --output text
```

```
14feb6b4-f96d-40cf-99be-9f3951d182d7	5591	2026-11-29T04:10:08+00:00	True
036eeaac-6702-41f8-9077-985bb416f882	5591	2026-11-29T04:07:03+00:00	False
```

If a change ever went badly wrong, the older version could be restored. (The queue replacement in 13.5 didn't add a version: Terraform only writes the state when it actually changes, and the new queue had the same name and URL.)

## 13.7 Clean up

The app first, then the bucket (it holds the app's state):

```powershell
terraform destroy "-var=password_version=2"
cd ..\bootstrap
terraform destroy
```

```
Destroy complete! Resources: 3 destroyed.
Destroy complete! Resources: 4 destroyed.
```

To use the lab again from the start, rename `app\backend.tf` back to `backend.tf.off` and delete `app\.terraform`.

## 13.8 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Backend initialization required` | You added or changed the backend block | `terraform init` (or `init -migrate-state` to bring existing state along) |
| `Error acquiring the state lock` | Another run holds the lock | Wait for it, or use `-lock-timeout=60s`. Only for a crashed run: `terraform force-unlock <ID>` |
| `NoSuchBucket` during init | The state bucket doesn't exist | Run `bootstrap` first |
| `Variables may not be used here` in the backend block | Backends can't use variables or locals | Write the values out in full |
| Plan wants to create everything again after init | You ran `init -reconfigure` (starts with empty state) or changed `key` | Change it back, then `init -migrate-state` |
| `Unsupported argument "value_wo"` | Old provider, or a resource without write-only arguments | Check the provider version and the resource's docs |

That's the end of Part 1. Next: [Part 2: Deploy the todo app](../deploy-the-app/README.md).
