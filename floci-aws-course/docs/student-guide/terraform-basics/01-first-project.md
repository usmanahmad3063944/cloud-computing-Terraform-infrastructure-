# Chapter 1: Your first Terraform project

Lab folder: `labs/terraform-basics/01-first-project` (one file: `main.tf`)

## About this lab

**Purpose:** go through the whole Terraform loop once, from an empty folder to a real resource and back to nothing. You use the simplest AWS service there is, so you can focus on Terraform itself.

**AWS services in this lab**

| Service | Stands for | What it does | Why we use it here |
|---|---|---|---|
| **S3** | **Simple Storage Service** | Stores files ("objects") in containers called **buckets**. Each bucket name is unique, and each object has a **key** (its path, such as `hello.txt`). Websites, backups, logs and app uploads usually live in S3. | Easy to see: you create a bucket and a text file in it, then find both in the Floci UI. |
| **STS** | **Security Token Service** | Answers "who am I?" (`GetCallerIdentity`) and hands out temporary credentials. | Not created. The provider calls it on every run to check your account (000000000000). |

**What you build:** one S3 bucket `tf-lab01-notes`, holding one file `hello.txt`.

**What you'll be able to do by the end:**

- Explain what Terraform does and what the state file is for.
- Run `init`, `plan`, `apply` and `destroy`, and read their output.
- Find what you created in the Floci UI and with the AWS CLI.
- Change a resource and watch Terraform update it instead of recreating everything.

## 1.1 What Terraform is

**Terraform** is a tool for *Infrastructure as Code*. You **describe** the infrastructure you want in text files (`.tf` files). Terraform compares that description with what really exists, then creates, changes or deletes things until they match.

- You write *what* you want ("a bucket called `tf-lab01-notes`"), not *how* to make it ("call CreateBucket, then PutBucketTagging ..."). This is called **declarative**.
- Terraform talks to AWS through a plugin called a **provider** (here: the AWS provider).
- Terraform remembers what it created in a **state file** (`terraform.tfstate`). That is how it knows what to change or delete later.

The everyday loop:

```
write .tf files → terraform init → terraform plan → terraform apply → (look in the UI) → terraform destroy
```

| Command | What it does |
|---|---|
| `terraform init` | Prepares the folder: downloads the providers the code needs. Run once per folder (and again after changing providers). |
| `terraform plan` | Shows what *would* change. Changes nothing. |
| `terraform apply` | Shows the plan again, asks "yes?", then makes the changes. With `-auto-approve` it doesn't ask. |
| `terraform destroy` | Deletes everything this folder's state knows about. |

## 1.2 Read the code

Open `main.tf`. It has four parts (all explained in later chapters):

```hcl
terraform {                     # 1. settings for Terraform itself (chapter 3)
  required_version = "~> 1.17.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "6.74.0" }
  }
}

provider "aws" {                # 2. how to reach AWS: here, Floci (chapters 5 and 6)
  region              = "us-east-1"
  profile             = "floci"
  allowed_account_ids = ["000000000000"]
  ...
  endpoints {
    s3  = "http://localhost:4566"
    sts = "http://localhost:4566"
    ...
  }
}

resource "aws_s3_bucket" "notes" {   # 3. things to create (chapter 4)
  bucket = "tf-lab01-notes"
  tags   = { Lab = "01-first-project" }
}

resource "aws_s3_object" "hello" {
  bucket  = aws_s3_bucket.notes.id   # a reference to the bucket above
  key     = "hello.txt"
  content = "Hello from Terraform and Floci!"
  ...
}

output "bucket_name" {          # 4. a value to print after apply (chapter 7)
  value = aws_s3_bucket.notes.bucket
}
```

## 1.3 Run it

```powershell
. .\floci\env.ps1                      # from the repo root, once per window
cd labs\terraform-basics\01-first-project
terraform init
```

`init` ends with `Terraform has been successfully initialized!`. It created:

| Item | What it is | Commit to Git? |
|---|---|---|
| `.terraform\` | The downloaded AWS provider (a big `.exe`) | No |
| `.terraform.lock.hcl` | The exact provider version and its checksums | Yes |

Now preview:

```powershell
terraform plan
```

```
Terraform will perform the following actions:

  # aws_s3_bucket.notes will be created
  + resource "aws_s3_bucket" "notes" {
      + bucket = "tf-lab01-notes"
      + arn    = (known after apply)
      ...
    }

  # aws_s3_object.hello will be created
  + resource "aws_s3_object" "hello" { ... }

Plan: 2 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + bucket_name = "tf-lab01-notes"
```

- `+` means *create*. Chapter 8 lists all the symbols.
- `(known after apply)`: AWS decides this value (such as an ARN) when it creates the resource.

Apply it:

```powershell
terraform apply
```

Terraform shows the same plan and asks `Enter a value:`. Type `yes`.

```
aws_s3_bucket.notes: Creating...
aws_s3_bucket.notes: Creation complete after 0s [id=tf-lab01-notes]
aws_s3_object.hello: Creating...
aws_s3_object.hello: Creation complete after 0s [id=tf-lab01-notes/hello.txt]

Apply complete! Resources: 2 added, 0 changed, 0 destroyed.

Outputs:

bucket_name = "tf-lab01-notes"
```

Notice the **order**: the bucket first, then the object. Terraform worked that out from the reference `aws_s3_bucket.notes.id`.

### Skip the question: -auto-approve

`-auto-approve` makes `apply` go ahead **without** asking `Enter a value:`. Terraform still prints the plan, then makes the changes right away:

```powershell
terraform apply -auto-approve
```

```
aws_s3_bucket.notes: Refreshing state... [id=tf-lab01-notes]
aws_s3_object.hello: Refreshing state... [id=tf-lab01-notes/hello.txt]

No changes. Your infrastructure matches the configuration.

Apply complete! Resources: 0 added, 0 changed, 0 destroyed.
```

(Nothing changed here because you already applied. Section 1.5 uses it on a real change.)

`destroy` takes it too: `terraform destroy -auto-approve` deletes everything without asking.

**When to use it:** in scripts and CI pipelines, where nobody is there to type `yes`, and in these labs once you have **read the plan** with `terraform plan`. **When not to:** on anything important without reading the plan first. The `yes` prompt is your last chance to stop a mistake, and `-auto-approve` removes it. A safer pattern for real projects is a saved plan (`terraform plan "-out=x.tfplan"`, then `terraform apply x.tfplan`), which applies exactly what you reviewed. Chapter 8 shows it.

## 1.4 Look at it

**UI:** open http://localhost:4500 → **Storage**. Click `tf-lab01-notes`. The details pane shows its tag `Lab = 01-first-project`, and the **Objects** list below shows `hello.txt` (31 B).

The UI lists files but doesn't show what's inside them. Read the content with the CLI:

```powershell
aws s3 ls s3://tf-lab01-notes
aws s3 cp s3://tf-lab01-notes/hello.txt -
```

The second command prints `Hello from Terraform and Floci!`.

A new file appeared in the lab folder: **`terraform.tfstate`**. Open it in an editor (don't change it). It is JSON listing the two resources with all their attributes. This is Terraform's memory.

- Never edit it by hand. Never delete it while resources exist: Terraform would forget them, and `destroy` could no longer remove them.
- Never commit it to Git: it can contain secrets (chapter 7 shows one).

## 1.5 Change something

**Try it:** in `main.tf`, change the object's `content` to `"Hello again!"`, then:

```powershell
terraform plan
```

The plan shows `~ update in-place` for `aws_s3_object.hello` and `content` changing. You have read the plan, so apply it without the prompt:

```powershell
terraform apply -auto-approve
```

```
aws_s3_object.hello: Modifying... [id=tf-lab01-notes/hello.txt]
aws_s3_object.hello: Modifications complete after 0s [id=tf-lab01-notes/hello.txt]

Apply complete! Resources: 0 added, 1 changed, 0 destroyed.
```

Then read the file again with `aws s3 cp s3://tf-lab01-notes/hello.txt -`. In the UI (after **Refresh**), the size of `hello.txt` changes to 12 B.

**Try it:** run `terraform apply` again without changing anything. Terraform says `No changes. Your infrastructure matches the configuration.` Running it twice is safe: this is called **idempotent**.

## 1.6 Clean up

```powershell
terraform destroy
```

Type `yes`. Terraform deletes the object first, then the bucket (the reverse order of creation). **UI:** refresh Storage: the bucket is gone.

(`terraform destroy -auto-approve` does the same without asking. Use it only when you are sure you are in the right folder: it deletes everything in that folder's state.)

## 1.7 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `AWS account ID not allowed: ...` | The window is not pointed at Floci, or the profile is wrong | `. .\floci\env.ps1`, and check chapter 0.4 |
| `No valid credential sources found` | The `floci` profile is missing | Chapter 0.4 |
| `Failed to query available provider packages` ... `wsarecv: An existing connection was forcibly closed by the remote host` during `init` | Your network cuts the IPv6 connection to HashiCorp, and Terraform doesn't retry over IPv4 | From the repo root, run `.\scripts\install-terraform-provider.ps1` once (chapter 0, step 6). Then run `terraform init` again |
| `Installed hashicorp/aws v6.74.0 (unauthenticated)` and `Warning: Incomplete lock file information` | The provider came from your local plugin folder (after the script above) | Expected; nothing to fix (chapter 0, step 6) |
| `Error acquiring the state lock` | Another terraform command is still running in this folder | Wait for it, or close the other window |

Next: [Chapter 2: Terraform syntax](02-syntax.md).
