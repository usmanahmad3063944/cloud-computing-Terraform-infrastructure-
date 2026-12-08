# Chapter 9: What Floci and the Floci UI cannot show (yet)

Floci is an **emulator**: it answers AWS API calls the way AWS would, so Terraform and the AWS CLI work unchanged. But it isn't AWS, and the Floci UI isn't the AWS Console. This page lists every difference you meet in the Terraform-basics labs, so you know what is "Floci" and what is "AWS".

Checked with Floci 2.5.0 and Floci UI 0.8.0 on 2026-11-27. Newer versions may fix some of these.

## 9.1 What the Floci UI shows and what it doesn't

| Service (UI page) | You can see | You can't see in the UI | Use instead |
|---|---|---|---|
| **Storage** (S3) | Buckets, tags, versioning status, objects (name, size, date). Upload, create folders | The **content** of a file | `aws s3 cp s3://<bucket>/<key> -` |
| **SQS** | Queues, retention, visibility timeout, delay, message counts. Send, receive and purge messages | **Tags**, **redrive policy** (DLQ) | `aws sqs list-queue-tags`, `aws sqs get-queue-attributes --attribute-names All` |
| **SNS** | Topics | | |
| **DynamoDB** | Tables | | |
| **Parameter Store** (SSM) | Name, type, description, version, tags. **Edit tags** | Parameter **values** (even plain `String` ones) | `aws ssm get-parameter --name <name> --with-decryption` |
| **CloudWatch Logs** | Log groups, retention, log streams | Log group tags | `aws logs list-tags-for-resource` |
| **Networking** | VPCs, subnets, security groups with inbound/outbound rules | NACLs, NAT gateways (no pages) | `aws ec2 describe-network-acls`, `describe-nat-gateways` |
| **Identity** (IAM) | Users, roles, policies; a role's **trust policy** (JSON tab), tags | A role's **inline policies**, instance profiles | `aws iam get-role-policy`, `aws iam list-instance-profiles` |
| **Compute** | Instances, AMIs | (Shows ~31 resources on a fresh install: Floci's built-in AMIs, not servers) | |

General UI behaviour:

- **No region picker.** The UI shows `us-east-1` only. Resources in other regions exist but aren't listed (chapter 5: the us-west-2 queue). Use `aws ... --region us-west-2`.
- **No live refresh.** Click **Refresh** (or reload the page) after `apply` or `destroy`.
- The **Region** field in detail panes shows `-`. The region is in the ARN (`arn:aws:sqs:us-east-1:...`).
- The UI can **change** things (Edit tags, Delete, Send message). Changes you make there are **drift** for Terraform (chapter 8). That is a feature for learning, but remember Terraform will undo them on the next `apply`.

## 9.2 Behaviour that differs from real AWS

| What | On Floci | On real AWS | Chapter |
|---|---|---|---|
| Credentials | Any dummy keys work. Key `test` = root of account `000000000000`. A 12-digit key acts as that account ID | Real keys look like `AKIA...`, belong to one account and must be kept secret | 0, 6 |
| IAM policy checks | Only because the course turns them on (`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED`). Floci's default: allow everything | Always on | 6 |
| SQS queue URL | `http://floci:4566/000000000000/<name>`: no region, and `floci` only works inside Docker (use `localhost:4566` from Windows) | `https://sqs.<region>.amazonaws.com/<account>/<name>` | 5, 7 |
| Creating an SQS queue | Takes ~25 s in Terraform (the provider's check waits its full time) | Usually a few seconds | 2 |
| Amazon Linux AMI parameter | Always `ami-0abcdef1234567891` | A new ID every few weeks | 4 |
| Default VPC | `vpc-default-us-east-1`, `172.31.0.0/16`, 3 subnets (a-c) | Random ID (`vpc-0abc...`), same CIDR, one subnet per AZ (6 in us-east-1) | 4 |
| Availability Zones | `us-east-1a`, `-1b`, `-1c` | `us-east-1a` to `-1f` | 4 |
| Bucket tags (S3 Control API) | Need the endpoint `http://localhost.floci.io:4566` (a public DNS name that points at your own laptop) | Automatic | 5 |
| Bucket address | Needs `s3_use_path_style = true` | Virtual-host style (`<bucket>.s3.amazonaws.com`) works by default | 5 |
| Cost and limits | Free, no quotas | Costs money, has service quotas | — |

## 9.3 Windows and PowerShell (not Floci, but you'll meet them)

| What | Fix |
|---|---|
| PowerShell splits `-out=lab.tfplan` and `-replace=aws_sns_topic.alerts` at the dot (`Too many command line arguments`) | Quote the whole option: `"-out=lab.tfplan"` |
| `terraform fmt -diff` fails: `"diff": executable file not found` | Use `terraform fmt -check`, then `terraform fmt` |
| `terraform init`: `An existing connection was forcibly closed by the remote host` (the network cuts IPv6 to HashiCorp) | `.\scripts\install-terraform-provider.ps1` once (chapter 0, step 6) |
| `running scripts is disabled on this system` | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` |
| Settings from `. .\floci\env.ps1` are gone | They only last for that window. Run it in every new window |

## 9.4 Things these labs don't use yet

Part 2 uses more services (ECS, ECR, EFS, EC2, load balancers ...). Their Floci limitations are explained where you meet them, and collected in Part 2's chapter 25.5. One to know already: in Floci, security-group rules are **checked** only for some traffic. Part 2 shows exactly which rules are enforced.

Next: [chapter 10, Input variables](10-variables.md).
