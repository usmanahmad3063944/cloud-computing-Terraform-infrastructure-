# Chapter 5: Providers

Lab folder: `labs/terraform-basics/05-providers` (`versions.tf`, `providers.tf`, `main.tf`, `outputs.tf`)

## About this lab

**Purpose:** understand the **provider**, the plugin that connects Terraform to AWS. You learn how to configure it (region, endpoints, default tags), how to pin and lock its version, and how to use **two configurations** of it at once to deploy into **two AWS regions**. This is what companies do for **disaster recovery**: if one region has an outage, a copy in another region keeps working.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **Region** | | A separate AWS location (`us-east-1` = North Virginia, `us-west-2` = Oregon). Resources in one region are independent of the other: same names are allowed, and ARNs differ. | We create the same queue in `us-east-1` and in `us-west-2`. |
| **SQS** | **Simple Queue Service** | A message queue (see chapter 2). | Simple and fast to create, so the lab focuses on providers, not on the service. |
| **ARN** | **Amazon Resource Name** | The unique ID of anything in AWS: `arn:aws:sqs:us-east-1:000000000000:tf-lab05-jobs` = partition : service : region : account : name. | Shows that the two queues are different resources: only the region part differs. |
| **Tags** | | Key-value labels on resources (`Course = terraform-basics`). Used to find, group and bill resources. | `default_tags` puts tags on every resource a provider creates. |
| **STS** | **Security Token Service** | (See chapter 1.) | Not created: each provider configuration calls it to check which account it's in. |

**What you build:** two SQS queues named `tf-lab05-jobs`, one in `us-east-1` and one in `us-west-2`, with different default tags.

**What you'll be able to do by the end:**

- Explain every line of the AWS provider block used in this course, including why `endpoints` point at Floci.
- Read and write version constraints (`=`, `>=`, `~>`) and explain the lock file.
- Deploy to several regions with provider **aliases**, or with the newer per-resource `region` argument.
- Explain what regions and ARNs are.

## 5.1 What a provider is

Terraform itself knows nothing about AWS. A **provider** is a plugin that knows one platform's API: which resource types exist (`aws_s3_bucket` ...), which arguments they take, and how to create, read, update and delete them.

- `required_providers` (chapter 3) says **which** provider and version to download.
- The `provider "aws" { ... }` block says **how to connect**: region, credentials, endpoints and defaults.

## 5.2 The provider block, line by line

```hcl
provider "aws" {
  region                  = "us-east-1"
  profile                 = "floci"
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  s3_use_path_style       = true

  endpoints {
    s3        = "http://localhost:4566"
    s3control = "http://localhost.floci.io:4566"
    sqs       = "http://localhost:4566"
    sts       = "http://localhost:4566"
  }

  default_tags {
    tags = { Course = "terraform-basics", ManagedBy = "terraform" }
  }
}
```

| Argument | Why we set it |
|---|---|
| `region` | Every regional resource is created here. Data sources read here. |
| `profile` | Which credentials to use (chapter 6). |
| `allowed_account_ids` | A safety lock: if the credentials belong to any other account, Terraform stops before changing anything. |
| `skip_metadata_api_check` | Don't look for an EC2 metadata service. A laptop has none. |
| `s3_use_path_style` | Use `http://localhost:4566/<bucket>` instead of `http://<bucket>.localhost:4566`. Windows cannot resolve bucket names as sub-domains of `localhost`. |
| `endpoints { ... }` | Send each listed service to Floci instead of `https://<service>.<region>.amazonaws.com`. |
| `default_tags` | Tags added to **every** resource this provider creates. |

### About endpoints

Each lab lists only the services it uses. **A service that is not listed would go to real AWS**, where the dummy keys fail with an error. So if you add a resource of a new service (say `aws_kms_key`), add its endpoint too (`kms = "http://localhost:4566"`). The names are the provider's service names: `dynamodb`, `ec2`, `iam`, `logs` (CloudWatch Logs), `s3`, `sns`, `sqs`, `ssm`, `sts` and so on.

`allowed_account_ids` protects you either way: real AWS credentials would report a different account, and Terraform would stop.

**Floci note (`s3control`):** bucket **tags** use a separate API, S3 Control, whose address starts with your account ID (`000000000000.<endpoint>`). `000000000000.localhost` does not resolve on Windows, but `localhost.floci.io` is a public DNS name that points at `127.0.0.1` for every sub-domain. That's why that one line differs. It needs a working internet DNS lookup.

## 5.3 Version constraints

`versions.tf` pins the exact provider version. Other forms you will see:

| Constraint | Allows |
|---|---|
| `"6.74.0"` or `"= 6.74.0"` | exactly 6.74.0 |
| `">= 6.0"` | 6.0 or anything newer, even 7.x |
| `"~> 6.74"` | 6.74 and newer 6.x (`>= 6.74, < 7.0`) |
| `"~> 6.74.0"` | 6.74.x patches only (`>= 6.74.0, < 6.75.0`) |
| `">= 6.70, < 6.80"` | a range |

`~>` ("pessimistic constraint") allows only the **right-most** number to grow.

## 5.4 The lock file

`terraform init` writes `.terraform.lock.hcl`:

```hcl
provider "registry.terraform.io/hashicorp/aws" {
  version     = "6.74.0"
  constraints = "6.74.0"
  hashes = [
    "h1:...",
    "zh:...",
  ]
}
```

- It records the **exact** version chosen and the checksums of the download.
- Later `init` runs reuse that version even if the constraint would allow a newer one, so everyone on the team gets the same provider.
- Commit it to Git.
- `terraform init -upgrade` picks the newest version the constraints allow and rewrites the file.

See what the folder needs:

```powershell
terraform providers
```

```
Providers required by configuration:
.
└── provider[registry.terraform.io/hashicorp/aws] 6.74.0
```

## 5.5 Several configurations of one provider: alias

`providers.tf` in this lab has **two** `aws` provider blocks:

```hcl
provider "aws" {             # the default: no alias
  region = "us-east-1"
  ...
}

provider "aws" {
  alias  = "west"            # a second configuration
  region = "us-west-2"
  ...
}
```

A resource uses the default unless you name another one with `provider = aws.<alias>`:

```hcl
resource "aws_sqs_queue" "east" {
  name = "tf-lab05-jobs"                 # -> us-east-1
}

resource "aws_sqs_queue" "west" {
  provider = aws.west
  name     = "tf-lab05-jobs"             # -> us-west-2 (same name is fine: regions are separate)
}
```

Typical uses: a copy in a second region for disaster recovery, a second account, or a resource that must live in `us-east-1` (such as CloudFront certificates).

## 5.6 default_tags

Each provider block here has `default_tags`. The `west` one adds `Copy = "disaster-recovery"`. Terraform shows two tag attributes:

- `tags`: what you wrote on the resource.
- `tags_all`: your tags **plus** the provider's `default_tags`. This is what AWS gets.

## 5.7 Run the lab

```powershell
cd labs\terraform-basics\05-providers
terraform init
terraform apply
```

```
regions = ["us-east-1", "us-west-2"]
west_queue_tags = tomap({
  "Copy" = "disaster-recovery"
  "Course" = "terraform-basics"
  "Lab" = "05-providers"
  "ManagedBy" = "terraform"
})
```

Check both queues. Same name, different regions, so different ARNs:

```powershell
aws sqs get-queue-attributes --region us-east-1 --queue-url http://localhost:4566/000000000000/tf-lab05-jobs --attribute-names QueueArn
aws sqs get-queue-attributes --region us-west-2 --queue-url http://localhost:4566/000000000000/tf-lab05-jobs --attribute-names QueueArn
```

```
"QueueArn": "arn:aws:sqs:us-east-1:000000000000:tf-lab05-jobs"
"QueueArn": "arn:aws:sqs:us-west-2:000000000000:tf-lab05-jobs"
```

**UI:** SQS shows **one** `tf-lab05-jobs`: the us-east-1 queue.

**Floci note:** the Floci UI has no region picker and shows us-east-1 only. The us-west-2 queue exists, as the CLI proves, but you can't see it in the UI.

**Floci note:** Floci's queue URLs have no region in them (`http://floci:4566/000000000000/tf-lab05-jobs` for both). On real AWS they would be `https://sqs.us-east-1.amazonaws.com/...` and `https://sqs.us-west-2.amazonaws.com/...`. The `floci` host name is Floci's name inside Docker. From Windows, use `localhost:4566` instead, as above.

### New in AWS provider 6: a `region` on each resource

Since provider version 6.0, **every resource has a `region` argument**. Terraform records each resource's region in the state. For "same account, another region", you don't need an alias anymore:

```hcl
resource "aws_sqs_queue" "west" {
  region = "us-west-2"        # instead of: provider = aws.west
  name   = "tf-lab05-jobs"
}
```

Aliases are still the way to use **different settings**: other credentials, another account, or other `default_tags`.

**Try it** (run `terraform plan` after each step, and **don't apply**):

1. In `main.tf`, replace `provider = aws.west` with `region = "us-west-2"`. The plan only removes the tag `Copy = "disaster-recovery"`: that tag came from the `west` provider's `default_tags`. The queue stays where it is.
2. Change it to `region = "us-west-1"`. Now the plan says `aws_sqs_queue.west must be replaced` and `region = "us-west-2" -> "us-west-1" # forces replacement`. A resource can't move between regions, so Terraform would delete it and create a new one.
3. Put `provider = aws.west` back. `terraform plan` → `No changes`.

Clean up:

```powershell
terraform destroy
```

Next: [Chapter 6: Passing credentials to the provider](06-credentials.md).
