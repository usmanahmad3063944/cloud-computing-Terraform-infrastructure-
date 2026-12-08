# Step 9b: EC2 lab (instance, user data, tags, SSM Run Command, egress rules)

**Date:** 2026-11-27
**Status:** PASS, after an instructor decision. The approved demo was changed to the **egress lab** (see `DECISIONS.md`, 2026-11-27).
- Terraform builds one Amazon Linux 2023 instance: AMI from the AWS public SSM parameter, user data, tags, an instance profile with `AmazonSSMManagedInstanceCore`, and security group `todo-sg-lab`.
- Students run checks inside it with SSM Run Command, change outbound rules in Terraform, and watch connections switch between BLOCKED and ALLOWED.
- The lab is off by default and switches on and off cleanly.

**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4

## Goal
Teach the EC2 basics that the ECS app doesn't cover:
- AMI lookup, instance type, private subnet
- user data, tags
- instance profile (IAM role for an instance)
- managing an instance **without SSH** using SSM Run Command

Show security groups working from an EC2 instance.

## Why the demo changed (spike first, `00-spike-*.txt`)
The approved demo was: sg-db with no rule → BLOCKED, then a CIDR rule for the EC2 subnet → ALLOWED. Step 4 had only tried it in the *default* VPC, so it was re-checked in the course VPC (10.0.0.0/16).

| Rule | Result |
|---|---|
| sg-db ingress 5432 from the app-a subnet `10.0.11.0/24` | BLOCKED |
| sg-db ingress 5432 from the instance's own IP `10.0.11.24/32` | BLOCKED |
| sg-db ingress 5432 from `0.0.0.0/0` (positive control) | ALLOWED |
| sg-db ingress 5432 from `172.16.0.0/12` (Docker range) | ALLOWED |

**Cause:**
- Floci *reports* the instance at `10.0.11.24`, but inside the instance the only addresses are Docker ones (`172.17.0.2`, `172.18.0.6`).
- The receiving security group is matched against that hidden source address. So no AWS-style ingress rule (subnet CIDR, /32, or SG reference, Step 4) can allow EC2 traffic.

**Egress on the instance's own group works** (`00-spike-egress3.txt`, each case from an empty egress list, sg-db temporarily open):

| Egress rule on the lab SG | Expected | Got |
|---|---|---|
| none | BLOCKED | BLOCKED |
| 5432 to 0.0.0.0/0 | ALLOWED | ALLOWED |
| 5432 to VPC CIDR 10.0.0.0/16 | ALLOWED | ALLOWED |
| 5432 to db subnets 10.0.21.0/24 + 10.0.22.0/24 | ALLOWED | ALLOWED |
| 5432 to security group sg-db | ALLOWED | ALLOWED |
| 5432 to the wrong subnet 10.0.11.0/24 | BLOCKED | BLOCKED |
| wrong port 5433 to sg-db | BLOCKED | BLOCKED |
| 5432 to the wrong group sg-frontend | BLOCKED | BLOCKED |

Egress to the internet was also enforced: none → BLOCKED, port 80 only → HTTPS BLOCKED, 443 → ALLOWED (`00-spike-egress2.txt`, internet part).

The instructor chose the egress lab (2026-11-27). The first spike run had a leftover rule (a two-CIDR rule creates two rule IDs), so it was redone from a clean state. `00-spike-egress.txt` and the database part of `00-spike-egress2.txt` are kept only as a record.

## Docs checked (2026-11-27)
- **Floci EC2** (https://floci.io/floci/services/ec2/):
  - The AMI catalog maps `ami-0abcdef1234567891` (AL2023) to `public.ecr.aws/amazonlinux/amazonlinux:2023`.
  - User data "is decoded… and executes the script directly".
  - The enforcement setting creates "an nftables default-deny policy" per instance, "using emulated ENI addresses and security-group membership before translating to Docker addresses". The receiving side didn't behave that way for EC2 sources (above).
  - IMDS is on host port 9169. Step 4 already found it fails under enforcement, and it still does ("Could not start link-local IMDS proxy").
- **Floci SSM:** `AWS-RunShellScript` Run Command works (Step 4). The public parameter `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64` resolves to `ami-0abcdef1234567891` (checked with the CLI).
- **AWS provider 6.74.0:**
  - `aws_instance` (`metadata_options.http_tokens`, `user_data_replace_on_change`)
  - `data aws_ssm_parameter` (`insecure_value`)
  - `aws_iam_instance_profile`
  - `aws_vpc_security_group_egress_rule` / `_ingress_rule`

## Files
| File | What it holds |
|---|---|
| `infra/modules/ec2-lab/main.tf` (new) | AMI from the SSM public parameter. Role `todo-ec2-lab` (trust `ec2.amazonaws.com`) + `AmazonSSMManagedInstanceCore` + instance profile. SG `todo-sg-lab`: **no inbound**, egress 443 always (the SSM agent needs it on AWS), egress 80 (`allow_http_out`), egress 5432 to sg-db (`allow_db_out`), and sg-db ingress from sg-lab (`db_allows_lab`, the "works on AWS" rule). Instance `t3.micro` in app-a, no public IP, IMDSv2 required, user data writes `/opt/todo-lab/hello.txt`, tags `Name`, `Lab` |
| `infra/envs/local/main.tf`, `variables.tf`, `outputs.tf` | `module "ec2_lab"` with `count = var.ec2_lab_enabled ? 1 : 0` (default **off**). Switches `ec2_lab_allow_http_out`, `ec2_lab_allow_db_out`, `ec2_lab_db_allows_lab`. Output `ec2_lab` (null when off) |
| `scripts/ec2-lab-check.ps1` (new, for students) | Runs `aws ssm send-command` + `get-command-invocation` (prints both commands) and shows: user data result, HTTPS out, HTTP out, Postgres to `db.todo.local:5432` |
| `DECISIONS.md` | New row: EC2 lab SG demo changed to the egress lab |
| `evidence/step09b/*.ps1` | Spike, CLI check and exercise scripts |

## Commands and results
1. **Terraform** (`01-plan.txt`, `02-apply.txt`, `tf-debug-apply.log`):
   - With the lab off, `plan` → `No changes`. With `-var=ec2_lab_enabled=true`, `plan` → `6 to add`, and `apply` → `6 added` (instance ready in 10 s).
   - The debug log has 146 requests: 145 to `localhost:4566` and 1 to `000000000000.localhost.floci.io:4566` (s3control).
   - A second plan → `No changes`.
2. **CLI** (`03-cli-checks.txt`):
   - Instance `running`, `t3.micro`, AMI `ami-0abcdef1234567891` (= the SSM parameter value, `al2023-ami-2023.0.20230315.0-kernel-6.1-x86_64`, owner 137112412989).
   - Private IP `10.0.11.25` in app-a, no public IP, instance profile `todo-ec2-lab`, IMDS tokens `required`.
   - Tags `Name=todo-ec2-lab`, `Lab=step-9b`, `Project`, `ManagedBy`.
   - User data is stored and decodes to the script.
   - `todo-sg-lab`: inbound none, outbound only 443.
   - Role has `AmazonSSMManagedInstanceCore`.
3. **Exercises** (`04-exercises.txt`, run as students will: switch → `terraform apply` → `scripts\ec2-lab-check.ps1`):

| # | Terraform switch(es) | Change | HTTPS out | HTTP out | Postgres → db.todo.local | Matches AWS? |
|---|---|---|---|---|---|---|
| 0 | (defaults) | only 443 out | ALLOWED | **BLOCKED** | BLOCKED | yes |
| 1 | `ec2_lab_allow_http_out=true` | + egress 80 (1 added) | ALLOWED | **ALLOWED** | BLOCKED | yes |
| 2a | + `ec2_lab_allow_db_out=true` | + egress 5432 to sg-db (1 added) | ALLOWED | ALLOWED | **BLOCKED**: sg-db doesn't accept the lab instance | yes ("both sides must allow") |
| 2b | + `ec2_lab_db_allows_lab=true` | + sg-db ingress 5432 from sg-lab (1 added) | ALLOWED | ALLOWED | BLOCKED | **no**: AWS would ALLOW. Floci limitation, goes in a "Floci vs AWS" box |
| 2c | only `ec2_lab_db_allows_lab=true` | egress 80 and 5432 removed (2 destroyed) | ALLOWED | **BLOCKED** | BLOCKED | yes |
| 3 | (defaults) | sg-db rule removed (1 destroyed) | ALLOWED | BLOCKED | BLOCKED | yes |

- User data ran on the first check ("Hello from the todo EC2 lab. User data ran at … 23:00:25 UTC"). On Floci it finishes about 1–2 minutes after the instance reports `running`. The check script says "not finished yet" until then.
- **Why 2a can be trusted:** the spike showed that the same egress rule does allow the connection when sg-db accepts it. So BLOCKED in 2a is the database side refusing, not the egress rule failing.

4. **UI** (Floci UI 0.8.0):
   - `05-ui-ec2-instance-tags.jpg`: Compute → `todo-ec2-lab` running in us-east-1a with its 4 tags. The terminated spike instance is also listed; Floci keeps terminated instances for 1 hour.
   - `06-ui-sg-lab-egress.jpg`: Networking → Security Groups → `todo-sg-lab`: **Inbound rules (0)**, **Outbound rules (2)**: TCP 443 and TCP 80 to `0.0.0.0/0` (taken during exercise 1).
   - **Not visible in the UI:**
     - Run Command history: no SSM commands page, and Activity only lists changes made in the UI.
     - Run Command output to CloudWatch Logs (`--cloud-watch-output-config`): Floci reports Success but writes nothing.
     - Students see the results in PowerShell instead.
5. **Teardown** (`07-teardown.txt`): `terraform apply` with the default (lab off) → `7 destroyed`. 0 instance containers and no `todo-sg-lab` are left, sg-db is back to its single rule (5432 from sg-backend), and `plan` → `No changes`.

## Findings and limits (for the course notes)
1. **Ingress rules don't match traffic from EC2 instances.** Floci compares the receiving SG against the instance's hidden Docker address (`172.18.x`), not its reported private IP (`10.0.11.x`). Subnet CIDR, /32 and SG-reference rules all fail; only `0.0.0.0/0` works. This drives the decision above and the "Floci vs AWS" box for exercise 2b.
2. **On AWS the SSM agent needs outbound 443** (to the Systems Manager endpoints, through the NAT gateway here). That's why the lab SG always keeps 443. On Floci, Run Command reaches the instance even without it, which the guide should mention.
3. **Not shown as a managed instance.** `describe-instance-information` doesn't list the instance, although Run Command works. On AWS it would appear with PingStatus Online.
4. **IMDS still fails** under SG enforcement (Floci log: "Could not start link-local IMDS proxy … 404"). The instance profile is correct for AWS but unused on Floci. IMDSv2 is set as on AWS.
5. **User data is slow.** It runs 1–2 minutes after `running` (after Floci starts sshd).
6. **The UI has no Run Command view**, and `--cloud-watch-output-config` is accepted but writes nothing.
7. **There are two security groups named `default`** in the UI list: the default VPC's and todo-vpc's. Students may ask about this; every VPC gets its own default SG.

## Next
- **Phase A** (build the app), needed before Step 12.
