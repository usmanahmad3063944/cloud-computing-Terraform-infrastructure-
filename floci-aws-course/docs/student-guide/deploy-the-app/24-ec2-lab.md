# Chapter 24: Side lab: a virtual server (EC2)

Your folder: `labs/todo-app` → new module `modules/ec2-lab`

## About this lab

**Purpose:** the todo app runs on containers, but EC2 virtual servers are still the most basic AWS compute service, and you'll meet them everywhere. In this side lab you start one **EC2 instance**, run commands on it **without SSH** (SSM Run Command), and use it to learn **outbound** security-group rules: what a server may connect **to**. You switch rules on and off and watch connections change.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **EC2** | **Elastic Compute Cloud** | Virtual servers (**instances**). You pick an image, a size and a subnet. | `todo-ec2-lab`, one small instance in `app-a`. |
| **AMI** | **Amazon Machine Image** | The disk image an instance starts from. | Amazon Linux 2023, found through a public SSM parameter (chapter 4). |
| **Instance type** | | The size: CPU and memory. | `t3.micro`. |
| **User data** | | A script that runs **once**, as root, on the first boot. | Writes `/opt/todo-lab/hello.txt`. |
| **Instance profile** | | The wrapper that attaches an IAM role to an instance. | Role with `AmazonSSMManagedInstanceCore`, for the SSM agent. |
| **IMDSv2** | **Instance Metadata Service** version 2 | The address inside an instance where it gets its role credentials. Version 2 needs a session token (safer). | Required. |
| **SSM Run Command** | **Systems Manager** | Sends a script to an instance's SSM agent and returns the output. No SSH, no open inbound port. | How you run the checks. |

**What you build:** a role and instance profile, a security group with no inbound rules, an instance, and outbound rules you switch on and off (6 resources, plus 3 rules you switch on in the exercises).

**What you'll be able to do by the end:**

- Launch an instance with Terraform: AMI, type, subnet, user data, role, tags.
- Manage an instance without SSH, through SSM Run Command.
- Write outbound rules, and explain why **both** sides must allow a connection.
- Turn a whole module on and off with `count` on the module block.

## 24.1 Inbound vs outbound

So far every rule you wrote was **inbound**: who may connect *to* a group. **Outbound** rules say where members may connect *to*. The app's groups allow all outbound traffic (chapter 19). This instance gets almost none, so you can see outbound rules work:

```
todo-ec2-lab (sg-lab: NO inbound rules)
   ├── 443  ──▶ internet       always allowed (the SSM agent needs it on AWS)
   ├── 80   ──▶ internet       exercise 1: off → on
   └── 5432 ──▶ sg-db          exercise 2: needs sg-lab's outbound rule AND sg-db's inbound rule
```

There's no SSH and no inbound port at all. The SSM agent on the instance opens an **outbound** connection to Systems Manager and fetches commands. That is how AWS recommends managing servers today.

## 24.2 The module

```powershell
New-Item -ItemType Directory ..\..\modules\ec2-lab -Force | Out-Null
```

**New file** `modules/ec2-lab/main.tf`:

```hcl
# EC2 lab module: one Amazon Linux 2023 instance to learn the EC2 basics
# (AMI, instance type, user data, tags, instance profile, SSM Run Command) and OUTBOUND (egress)
# security-group rules. The todo app itself runs on ECS.
# Floci 2.5.0 notes:
#   - Egress rules on the instance's own security group are enforced like on AWS.
#   - Ingress rules on OTHER groups do not match traffic coming from an instance (Floci sees the
#     instance's internal Docker address), so "sg-db allows sg-lab" works on AWS but not here.
#   - The instance metadata service (IMDS) is not available, so the instance profile is not used on Floci.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "vpc_id" {
  description = "VPC of the lab security group"
  type        = string
}

variable "subnet_id" {
  description = "Private subnet for the instance (app-a)"
  type        = string
}

variable "db_security_group_id" {
  description = "Security group of the database task (sg-db), used by the 'both sides must allow' exercise"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "allow_http_out" {
  description = "Exercise 1: allow the instance to open HTTP (port 80) connections to the internet"
  type        = bool
  default     = false
}

variable "allow_db_out" {
  description = "Exercise 2: allow the instance to open Postgres (5432) connections to the database tasks"
  type        = bool
  default     = false
}

variable "db_allows_lab" {
  description = "Exercise 2 (AWS only): let sg-db accept 5432 from the lab instance. Floci 2.5.0 does not apply it."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------- AMI
# The AWS way to find the newest Amazon Linux 2023 image: AWS publishes its ID in a public SSM parameter.
# No hard-coded AMI ID, so the code keeps working when AWS releases a new image.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ---------------------------------------------------------------- instance role (instance profile)
# The SSM agent on the instance uses this role to talk to Systems Manager (Run Command, Session Manager).
# An "instance profile" is the container that attaches a role to an EC2 instance.
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lab" {
  name               = "${var.name}-ec2-lab"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
  tags               = { Name = "${var.name}-ec2-lab" }
}

# AWS managed policy with exactly what the SSM agent needs.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.lab.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "lab" {
  name = "${var.name}-ec2-lab"
  role = aws_iam_role.lab.name
}

# ---------------------------------------------------------------- security group
# No inbound rules at all: nobody needs to connect TO this instance. We manage it with SSM Run Command,
# which the agent fetches over an OUTBOUND connection. So no SSH port is open.
resource "aws_security_group" "lab" {
  name        = "${var.name}-sg-lab"
  description = "EC2 lab instance: no inbound, outbound rules set per exercise"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg-lab", Tier = "lab" }
}

# Always on: HTTPS out. On AWS the SSM agent must reach the Systems Manager endpoints over 443,
# otherwise Run Command cannot reach the instance. (Floci delivers commands without it.)
resource "aws_vpc_security_group_egress_rule" "https_out" {
  security_group_id = aws_security_group.lab.id
  description       = "HTTPS out (SSM agent, package downloads)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

# Exercise 1: HTTP out to the internet.
resource "aws_vpc_security_group_egress_rule" "http_out" {
  count = var.allow_http_out ? 1 : 0

  security_group_id = aws_security_group.lab.id
  description       = "HTTP out (exercise 1)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

# Exercise 2: Postgres out, ONLY to tasks that have sg-db (not to the whole internet).
resource "aws_vpc_security_group_egress_rule" "db_out" {
  count = var.allow_db_out ? 1 : 0

  security_group_id            = aws_security_group.lab.id
  description                  = "Postgres out to the database (exercise 2)"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = var.db_security_group_id
}

# Exercise 2, the other side: the database must also ACCEPT the connection.
# On AWS this rule makes the connection work. Floci 2.5.0 does not match it for EC2 traffic (see top).
resource "aws_vpc_security_group_ingress_rule" "db_from_lab" {
  count = var.db_allows_lab ? 1 : 0

  security_group_id            = var.db_security_group_id
  description                  = "Postgres from the EC2 lab instance (exercise 2)"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.lab.id
}

# ---------------------------------------------------------------- instance
resource "aws_instance" "lab" {
  ami                         = data.aws_ssm_parameter.al2023.insecure_value
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [aws_security_group.lab.id]
  iam_instance_profile        = aws_iam_instance_profile.lab.name
  associate_public_ip_address = false # private subnet: not reachable from the internet

  # Require IMDSv2 (session tokens) for the metadata service: the current AWS security recommendation.
  metadata_options {
    http_tokens = "required"
  }

  # User data: a script that runs once, as root, on the first boot. Here it only writes a file,
  # so you can check with Run Command that it ran.
  user_data                   = <<-EOT
    #!/bin/bash
    mkdir -p /opt/todo-lab
    echo "Hello from the ${var.name} EC2 lab. User data ran at $(date -u)." > /opt/todo-lab/hello.txt
  EOT
  user_data_replace_on_change = true # a changed script only runs on a NEW instance, so replace it

  tags = {
    Name = "${var.name}-ec2-lab"
    Lab  = "chapter-24"
  }
}

# ---------------------------------------------------------------- outputs
output "instance_id" {
  description = "ID of the lab instance (used with aws ssm send-command)"
  value       = aws_instance.lab.id
}

output "private_ip" {
  description = "Private IP address AWS assigned to the instance"
  value       = aws_instance.lab.private_ip
}

output "ami_id" {
  description = "AMI the instance was started from"
  value       = aws_instance.lab.ami
}

output "security_group_id" {
  description = "ID of todo-sg-lab"
  value       = aws_security_group.lab.id
}
```

- **`insecure_value`**: the SSM parameter data source marks its value as sensitive. An AMI ID isn't secret, so `insecure_value` reads it as a normal string.
- **`user_data_replace_on_change = true`**: user data runs only on the first boot, so a changed script means a **new** instance.

**Add to** `envs/local/variables.tf`:

```hcl
variable "ec2_lab_enabled" {
  description = "Chapter 24: create the EC2 lab instance"
  type        = bool
  default     = false
}

variable "ec2_lab_allow_http_out" {
  description = "Chapter 24 exercise 1: allow HTTP (80) out from the lab instance"
  type        = bool
  default     = false
}

variable "ec2_lab_allow_db_out" {
  description = "Chapter 24 exercise 2: allow Postgres (5432) out from the lab instance to sg-db"
  type        = bool
  default     = false
}

variable "ec2_lab_db_allows_lab" {
  description = "Chapter 24 exercise 2: let sg-db accept 5432 from the lab instance (works on AWS, not on Floci 2.5.0)"
  type        = bool
  default     = false
}
```

**Add to** `envs/local/main.tf`:

```hcl
# Chapter 24: EC2 side lab (one instance, user data, SSM Run Command, egress rules).
# Off by default. Turn it on in terraform.tfvars with ec2_lab_enabled = true, and off again after.
module "ec2_lab" {
  source = "../../modules/ec2-lab"
  count  = var.ec2_lab_enabled ? 1 : 0

  name                 = var.name
  vpc_id               = module.network.vpc_id
  subnet_id            = module.network.subnet_ids["app-a"]
  db_security_group_id = module.security.security_group_ids["db"]
  allow_http_out       = var.ec2_lab_allow_http_out
  allow_db_out         = var.ec2_lab_allow_db_out
  db_allows_lab        = var.ec2_lab_db_allows_lab
}
```

**`count` on a module block** turns the whole module on or off. With `count`, its outputs are read as `module.ec2_lab[0].instance_id`. When it is off there's no `[0]`, so the output below checks first:

**Add to** `envs/local/outputs.tf`:

```hcl
output "ec2_lab" {
  description = "EC2 lab instance (null when ec2_lab_enabled = false)"
  value = var.ec2_lab_enabled ? {
    instance_id       = module.ec2_lab[0].instance_id
    private_ip        = module.ec2_lab[0].private_ip
    ami_id            = module.ec2_lab[0].ami_id
    security_group_id = module.ec2_lab[0].security_group_id
  } : null
}
```

## 24.3 Run it

Switch the lab on: **add** this line at the end of `envs/local/terraform.tfvars`:

```hcl
ec2_lab_enabled = true
```

```powershell
terraform init
terraform apply
```

```
Plan: 6 to add, 0 to change, 0 to destroy.
module.ec2_lab[0].aws_iam_role.lab: Creation complete after 0s [id=todo-ec2-lab]
module.ec2_lab[0].aws_iam_role_policy_attachment.ssm_core: Creation complete after 0s [id=todo-ec2-lab/arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore]
module.ec2_lab[0].aws_security_group.lab: Creation complete after 1s [id=sg-04bee960537be4b47]
module.ec2_lab[0].aws_vpc_security_group_egress_rule.https_out: Creation complete after 1s [id=sgr-42afd3facca8fb37f]
module.ec2_lab[0].aws_iam_instance_profile.lab: Creation complete after 5s [id=todo-ec2-lab]
module.ec2_lab[0].aws_instance.lab: Creation complete after 11s [id=i-0d46567a258a04676]
Apply complete! Resources: 6 added, 0 changed, 0 destroyed.

Outputs:

ec2_lab = {
  "ami_id" = "ami-0abcdef1234567891"
  "instance_id" = "i-0d46567a258a04676"
  "private_ip" = "10.0.11.15"
  "security_group_id" = "sg-04bee960537be4b47"
}
(... the other outputs, unchanged)
```

**UI:** **Compute** → instances: `todo-ec2-lab`, **running**, `t3.micro`, private IP in `10.0.11.x`. **Networking** → security groups → `todo-sg-lab`: **Inbound rules (0)**, **Outbound rules (1)**: TCP 443.

## 24.4 Run commands on it, without SSH

`scripts\ec2-lab-check.ps1` sends a small shell script to the instance with **SSM Run Command** and prints the result. It is two AWS CLI calls, `aws ssm send-command` and `aws ssm get-command-invocation`; open the script to see them. Run it from `envs\local` (it reads `terraform output`):

```powershell
..\..\..\..\scripts\ec2-lab-check.ps1
```

```
aws ssm send-command --document-name AWS-RunShellScript --instance-ids i-0d46567a258a04676 ...
aws ssm get-command-invocation --command-id 48113f64-f58e-435d-9193-1ee95301e346 --instance-id i-0d46567a258a04676
Status: Success
Hello from the todo EC2 lab. User data ran at Sat Nov 28 21:47:02 UTC 2026.
HTTPS out (443) to the internet:   ALLOWED
HTTP  out (80)  to the internet:   BLOCKED
Postgres to db.todo.local:5432:    BLOCKED
```

- Line 1 is the file your **user data** wrote at first boot. On Floci this takes 2–3 minutes after `apply`. Until then the line says `user data: not finished yet`, so run the check again.
- HTTPS out is allowed (the 443 rule). HTTP out is **blocked**: no rule allows port 80 out.
- Postgres to the database is blocked too.

## 24.5 Exercise 1: allow HTTP out

```powershell
terraform apply "-var=ec2_lab_allow_http_out=true"
..\..\..\..\scripts\ec2-lab-check.ps1
```

```
module.ec2_lab[0].aws_vpc_security_group_egress_rule.http_out[0]: Creation complete after 1s [id=sgr-94c652f6237ff87bf]
Apply complete! Resources: 1 added, 0 changed, 0 destroyed.

aws ssm send-command --document-name AWS-RunShellScript --instance-ids i-0d46567a258a04676 ...
aws ssm get-command-invocation --command-id 1289c5f6-b969-4494-9b3f-0a9dcb205fb7 --instance-id i-0d46567a258a04676
Status: Success
Hello from the todo EC2 lab. User data ran at Sat Nov 28 21:47:02 UTC 2026.
HTTPS out (443) to the internet:   ALLOWED
HTTP  out (80)  to the internet:   ALLOWED
Postgres to db.todo.local:5432:    BLOCKED
```

One outbound rule added, and port 80 opens. **UI:** `todo-sg-lab` now shows 2 outbound rules.

## 24.6 Exercise 2: both sides must allow

Allow the instance to send Postgres traffic to `sg-db`:

```powershell
terraform apply "-var=ec2_lab_allow_http_out=true" "-var=ec2_lab_allow_db_out=true"
..\..\..\..\scripts\ec2-lab-check.ps1
```

```
module.ec2_lab[0].aws_vpc_security_group_egress_rule.db_out[0]: Creation complete after 1s [id=sgr-db21c9698dbadef22]
Apply complete! Resources: 1 added, 0 changed, 0 destroyed.

aws ssm send-command --document-name AWS-RunShellScript --instance-ids i-0d46567a258a04676 ...
aws ssm get-command-invocation --command-id f3dacf70-23b1-4787-8cf0-f483eedcd859 --instance-id i-0d46567a258a04676
Status: Success
Hello from the todo EC2 lab. User data ran at Sat Nov 28 21:47:02 UTC 2026.
HTTPS out (443) to the internet:   ALLOWED
HTTP  out (80)  to the internet:   ALLOWED
Postgres to db.todo.local:5432:    BLOCKED
```

Still **BLOCKED**, and that's the lesson: the instance's **outbound** rule lets the packet leave, but `sg-db` has no **inbound** rule that accepts it. A connection needs both: outbound on the sender and inbound on the receiver. (Replies need nothing: security groups are stateful.)

The second half is the rule `db_from_lab`: an **inbound** rule on `sg-db` that accepts 5432 from `sg-lab`. Switch it on too:

```powershell
terraform apply "-var=ec2_lab_allow_http_out=true" "-var=ec2_lab_allow_db_out=true" "-var=ec2_lab_db_allows_lab=true"
..\..\..\..\scripts\ec2-lab-check.ps1
```

```
module.ec2_lab[0].aws_vpc_security_group_ingress_rule.db_from_lab[0]: Creation complete after 0s [id=sgr-7088c996cb78b998f]
Apply complete! Resources: 1 added, 0 changed, 0 destroyed.

aws ssm send-command --document-name AWS-RunShellScript --instance-ids i-0d46567a258a04676 ...
aws ssm get-command-invocation --command-id a899fe10-1d09-48df-aa63-ab8992e5bd46 --instance-id i-0d46567a258a04676
Status: Success
Hello from the todo EC2 lab. User data ran at Sat Nov 28 21:47:02 UTC 2026.
HTTPS out (443) to the internet:   ALLOWED
HTTP  out (80)  to the internet:   ALLOWED
Postgres to db.todo.local:5432:    BLOCKED
```

**On real AWS this line now says ALLOWED.** On Floci 2.5.0 it stays BLOCKED, which is a Floci limit and not a mistake in your code. Floci sees traffic from an EC2 instance as coming from a hidden internal address, so inbound rules on *other* groups never match it. Outbound rules on the instance's own group (exercise 1) work exactly as on AWS. In chapter 23 you proved the same "both sides" idea between ECS tasks, where Floci does apply inbound rules.

**UI:** **Networking** → security groups → `todo-sg-db`: the inbound rules now include TCP 5432 from `todo-sg-lab`.

## 24.7 Switch the lab off

Remove `ec2_lab_enabled = true` from `terraform.tfvars` (or set it to `false`), then:

```powershell
terraform apply
```

```
Plan: 0 to add, 0 to change, 9 to destroy.
module.ec2_lab[0].aws_iam_role_policy_attachment.ssm_core: Destruction complete after 0s
module.ec2_lab[0].aws_vpc_security_group_egress_rule.http_out[0]: Destruction complete after 1s
module.ec2_lab[0].aws_vpc_security_group_ingress_rule.db_from_lab[0]: Destruction complete after 1s
module.ec2_lab[0].aws_vpc_security_group_egress_rule.db_out[0]: Destruction complete after 2s
module.ec2_lab[0].aws_vpc_security_group_egress_rule.https_out: Destruction complete after 2s
module.ec2_lab[0].aws_instance.lab: Destruction complete after 11s
module.ec2_lab[0].aws_iam_instance_profile.lab: Destruction complete after 0s
module.ec2_lab[0].aws_security_group.lab: Destruction complete after 0s
module.ec2_lab[0].aws_iam_role.lab: Destruction complete after 0s
Apply complete! Resources: 0 added, 0 changed, 9 destroyed.
```

The whole module is destroyed: the instance, its group and rules, the role and the profile, plus the `db_from_lab` rule on `sg-db`. You didn't pass the `-var` switches this time, but that doesn't matter: with the module off, none of its rules exist. The app keeps running: open http://localhost:8080.

**Floci notes:**

- The instance's private IP (`10.0.11.x`) can't be reached from other tasks, and the metadata service (IMDS) isn't available, so the instance profile isn't used. Run Command still works: Floci delivers commands without the agent's network path.
- The Floci UI has no Run Command page. The CLI (the script) shows the results.

## 24.8 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `The EC2 lab is off` | `ec2_lab_enabled` isn't `true` | Add it to `terraform.tfvars` and `apply` |
| `user data: not finished yet` | The instance is still booting. On Floci user data runs 2–3 minutes after the instance shows `running` | Wait a minute and run the check again |
| `Status: InProgress` or empty output | The command hasn't finished | Run the check again |
| `Invalid index` on `module.ec2_lab[0]` | An output reads the module while it is off | Keep the `var.ec2_lab_enabled ? ... : null` check |

Next: [Chapter 25: Tear it down](25-teardown.md).
