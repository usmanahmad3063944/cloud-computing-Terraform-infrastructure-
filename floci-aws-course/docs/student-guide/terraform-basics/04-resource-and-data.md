# Chapter 4: Resources and data sources

Lab folder: `labs/terraform-basics/04-resource-and-data` (`data.tf`, `main.tf`, `outputs.tf`, `providers.tf`)

## About this lab

**Purpose:** learn the difference between **creating** things (`resource`) and **reading** things that already exist (`data`). Real projects constantly build on things they didn't create: the network AWS gives you, a bucket another team made, the latest server image. The advanced part teaches the **meta-arguments** that work on every resource: `count`, `for_each`, `depends_on` and `lifecycle`.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **Region** and **AZ** | **AZ** = **Availability Zone** | A **region** (such as `us-east-1`) is a geographic area. Each region has several **AZs**: separate data centres, so one can fail without the others failing. | Read with data sources: AWS made them, you only look them up. |
| **VPC** | **Virtual Private Cloud** | Your own private network inside AWS, with an IP range (CIDR, such as `172.31.0.0/16`). Every region has a ready-made **default VPC**. | Read with a data source, then used to place the security group. |
| **Subnet** | | A slice of a VPC's IP range that lives in one AZ. Servers are started inside subnets. | Read with a data source (3 in Floci's default VPC). |
| **Security group** (SG) | | A **virtual firewall** for resources in a VPC. **Inbound** rules say what may connect in, **outbound** rules say what may go out. | Created: `tf-lab04-web`, allowing HTTPS (TCP 443) from inside the VPC. |
| **IAM** role | **Identity and Access Management** | IAM controls **who can do what** in an AWS account. A **role** is an identity that AWS services or people can temporarily "become". Its **trust policy** says who may use it. | Created: `tf-lab04-reader`, trusted by EC2. Its trust policy comes from a data source that builds JSON. |
| **AMI** | **Amazon Machine Image** | A template (operating system and software) used to start an EC2 server. **EC2** = **Elastic Compute Cloud**, AWS's virtual servers. | Read: the newest Amazon Linux 2023 AMI ID, from a public SSM parameter that AWS publishes. |
| **S3** | **Simple Storage Service** | (See chapter 1.) | A bucket **you create with the CLI** is read by Terraform. Terraform then writes a report file into it. |
| **SSM Parameter Store**, **SQS** | **Systems Manager**, **Simple Queue Service** | (See chapter 2.) | Used to show `for_each` (3 parameters), `count` (2 queues), `depends_on` and `lifecycle`. |

**What you build:** a security group with one inbound rule, an IAM role, a report file in a bucket made with the CLI, 3 feature-flag parameters, 2 worker queues and 2 more parameters for the `lifecycle` and `depends_on` examples.

**What you'll be able to do by the end:**

- Choose between `resource` and `data` for any situation.
- Use values from data sources (account, region, VPC, AMI) in resources.
- Make many copies of a resource with `count` and `for_each`, and know when to use which.
- Control ordering and changes with `depends_on` and `lifecycle`.
- Explain regions, AZs, VPCs, subnets, security groups, IAM roles and AMIs.

## 4.1 Resource vs data

| | `resource` block | `data` block |
|---|---|---|
| Purpose | **Create and manage** something | **Read** something that already exists |
| Terraform changes it? | Yes: create, update, delete | Never |
| Address | `aws_security_group.web` | `data.aws_vpc.default` (starts with `data.`) |
| In state | Yes | Yes (the values read), but `destroy` leaves the real thing alone |

```hcl
data "aws_vpc" "default" {          # READ the default VPC
  default = true
}

resource "aws_security_group" "web" {  # CREATE a security group in it
  name   = "tf-lab04-web"
  vpc_id = data.aws_vpc.default.id
}
```

Use a data source when something was made **outside this folder**: by hand, by the CLI, by another Terraform project, or by AWS itself (AMIs, regions, Availability Zones).

## 4.2 The data sources in this lab

`data.tf`:

| Data source | What it reads | Value on Floci |
|---|---|---|
| `aws_caller_identity.current` | Who you are | account `000000000000` |
| `aws_region.current` | The provider's region | `us-east-1` |
| `aws_availability_zones.available` | AZs in the region | `us-east-1a`, `-1b`, `-1c` |
| `aws_vpc.default` | The default VPC | `vpc-default-us-east-1`, `172.31.0.0/16` |
| `aws_subnets.default` | Subnet IDs in that VPC (with a `filter` block) | 3 subnets |
| `aws_ssm_parameter.al2023_ami` | AWS's public parameter with the newest Amazon Linux 2023 AMI | `ami-0abcdef1234567891` |
| `aws_s3_bucket.made_by_cli` | A bucket **you** create with the CLI first | `arn:aws:s3:::tf-lab04-made-by-cli` |
| `aws_iam_policy_document.ec2_can_assume` | Nothing: it only **builds** a JSON policy on your laptop | a trust policy |

## 4.3 The resources in this lab

`main.tf` uses those values:

| Resource | Uses | UI |
|---|---|---|
| `aws_security_group.web` + `aws_vpc_security_group_ingress_rule.https_from_vpc` | `data.aws_vpc.default.id` and `.cidr_block` | **Networking** → Security Groups → `tf-lab04-web` |
| `aws_iam_role.reader` | `data.aws_iam_policy_document.ec2_can_assume.json` | **Identity** → Roles → `tf-lab04-reader` |
| `aws_s3_object.report` | written **into** the CLI-made bucket; its text uses four data sources | **Storage** → `tf-lab04-made-by-cli` |
| meta-argument examples (4.5) | | **Parameter Store**, **SQS** |

## 4.4 Run the lab

The data source `made_by_cli` reads a bucket, so **create it first, outside Terraform**:

```powershell
cd labs\terraform-basics\04-resource-and-data
aws s3 mb s3://tf-lab04-made-by-cli
```

**Try it first:** delete that bucket again (`aws s3 rb s3://tf-lab04-made-by-cli`) and run `terraform init` and `terraform plan`. The plan fails: a data source must find what it looks for. Create the bucket again.

```powershell
terraform init
terraform apply
```

The outputs show what the data sources found:

```
account_id = "000000000000"
al2023_ami_id = "ami-0abcdef1234567891"
availability_zones = tolist(["us-east-1a", "us-east-1b", "us-east-1c"])
default_vpc = { "cidr_block" = "172.31.0.0/16", "id" = "vpc-default-us-east-1", "subnets" = 3 }
...
```

Read the file Terraform wrote into the CLI's bucket:

```powershell
aws s3 cp s3://tf-lab04-made-by-cli/written-by-terraform.txt -
```

```
Account: 000000000000
Region:  us-east-1
Zones:   us-east-1a, us-east-1b, us-east-1c
AMI:     ami-0abcdef1234567891
```

**UI:** check each row of the table in 4.3.

- **Networking** → Security Groups → `tf-lab04-web`: **Inbound rules (1)**: TCP 443 from `172.31.0.0/16`. **Outbound rules (0)**.
- **Identity** → `tf-lab04-reader` → **JSON** tab: `assumeRolePolicyDocument` is the JSON that `aws_iam_policy_document` built.

**Why 0 outbound rules?** When AWS creates a security group, it adds an "allow all outbound" rule. Terraform's `aws_security_group` **removes** that rule, so you only get the rules you wrote. Need outbound traffic? Add `aws_vpc_security_group_egress_rule` resources. This catches many people when they move from the console to Terraform.

**Floci note:** Floci's AMI parameter returns a fixed test ID (`ami-0abcdef1234567891`). On real AWS it changes whenever Amazon publishes a new image.

## 4.5 Meta-arguments (advanced)

**Meta-arguments** work on any resource type. They change *how* Terraform handles the resource, not what AWS gets.

### count: N numbered copies

```hcl
resource "aws_sqs_queue" "worker" {
  count = 2
  name  = "tf-lab04-worker-${count.index}"   # 0, 1
}
```

Addresses: `aws_sqs_queue.worker[0]`, `aws_sqs_queue.worker[1]`. All URLs: `aws_sqs_queue.worker[*].url` (the `[*]` "splat" takes one attribute from every copy). **UI:** SQS shows `tf-lab04-worker-0` and `-1`.

### for_each: one copy per key

```hcl
resource "aws_ssm_parameter" "feature" {
  for_each = toset(["search", "dark-mode", "export"])
  name     = "/tf-lab04/features/${each.key}"
  ...
}
```

Addresses: `aws_ssm_parameter.feature["search"]` and so on. **UI:** Parameter Store shows three `/tf-lab04/features/...` parameters.

Prefer `for_each` when items have names. With `count`, removing the *first* item shifts every index, and Terraform rebuilds the items after it. With `for_each`, only the removed key is deleted.

**Try it:** remove `"dark-mode"` from the set. `terraform plan` shows exactly one `-` destroy. Put it back.

### depends_on: an ordering rule Terraform cannot see

```hcl
resource "aws_ssm_parameter" "role_ready" {
  ...
  depends_on = [aws_iam_role.reader]
}
```

Normally references create the order. Use `depends_on` only when there is a real dependency without a reference, such as "this app needs that IAM policy attached before it starts". In the apply output, `role_ready` starts only after `aws_iam_role.reader` is done.

### lifecycle: change how changes are made

```hcl
resource "aws_ssm_parameter" "tuned_by_hand" {
  value = "initial value from Terraform"
  lifecycle {
    ignore_changes = [value]
  }
}
```

| Setting | Effect |
|---|---|
| `ignore_changes = [value]` | If someone changes `value` outside Terraform, Terraform leaves it alone |
| `prevent_destroy = true` | Any plan that would delete this resource fails with `Instance cannot be destroyed` (protects databases, for example) |
| `create_before_destroy = true` | When a resource must be replaced, make the new one first, then delete the old one (less downtime) |

**Try it (`ignore_changes`):**

```powershell
aws ssm put-parameter --name /tf-lab04/tuned-by-hand --value "changed by hand" --overwrite
terraform plan
```

The plan says `No changes`. Without `ignore_changes`, Terraform would put the old value back. Chapter 8 shows that case.

**Try it (`prevent_destroy`):** add `prevent_destroy = true` inside the same `lifecycle` block and run `terraform plan -destroy`. It fails with `Instance cannot be destroyed`. Remove the line again before cleaning up.

## 4.6 Clean up

```powershell
terraform destroy
aws s3 rb s3://tf-lab04-made-by-cli
```

`destroy` removes everything Terraform **created**, including the file it put in the bucket. The bucket itself came from a data source, so Terraform leaves it: you remove it with the CLI, the same way you made it.

Next: [Chapter 5: Providers](05-providers.md).
