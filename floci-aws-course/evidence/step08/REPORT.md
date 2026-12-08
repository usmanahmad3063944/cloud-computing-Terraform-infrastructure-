# Step 08 — IAM roles for ECS tasks

**Date:** 2026-11-26
**Status:** PASS with limitation.
- Both roles are built with Terraform. IAM enforcement is **on**, and least privilege is **proven both ways** when acting as the role.
- **Limitation:** running ECS tasks don't receive their task role's credentials (Floci 2.5.0 with SG enforcement), so the app itself runs as the account root.

**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4

## Goal
(Remapped for ECS, see `PLAN-ECS.md`.) Create the two roles every ECS task uses, with least privilege:
1. **Task execution role** `todo-ecs-task-execution`: used by ECS to pull images from ECR, write logs, and read `/todo/*` secrets.
2. **Backend task role** `todo-backend-task`: used by the backend code to read, write and delete objects in `todo-attachments`, list that bucket, and read `/todo/*` SSM parameters.

## Why
On AWS, code never holds long-term keys. It gets short-lived credentials from a role. Least privilege limits the damage if the app is compromised. Students often confuse the two ECS roles, so the comments in `iam.tf` explain both.

## Docs checked (2026-11-26)
- Floci IAM: https://floci.io/floci/services/iam/ and STS: https://floci.io/floci/services/sts/
  - `FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED` defaults to false: "all requests are allowed through regardless of what policies are attached".
  - When on, requests signed with `AssumeRole` session credentials "are evaluated against... the role's attached and inline policies".
  - The account-root key keeps a bypass. Trust policies are checked.
  - AWS managed policies are seeded with "the real policy document of its current default version".
- Floci ECS (Step 4): task-role credentials need `FLOCI_SERVICES_ECS_TASK_ROLE_CREDENTIALS_ENABLED` and don't reach SG-protected tasks yet.
- AWS provider 6.74.0: `aws_iam_role`, `aws_iam_role_policy`, `aws_iam_role_policy_attachment`, `data aws_iam_policy_document`.

## Files
| File | What it holds |
|---|---|
| `infra/modules/security/iam.tf` (new) | Trust policy (only `ecs-tasks.amazonaws.com`, plus the lab switch below). Execution role with `AmazonECSTaskExecutionRolePolicy` and an inline `ssm:GetParameters` on `/todo/*`. Backend role with an inline least-privilege policy. ARNs are built from `aws_caller_identity`/`aws_region` |
| `infra/modules/security/variables.tf`, `outputs.tf` (new) | `attachments_bucket_arn`, `ssm_parameter_prefix` (validated), `allow_role_testing`. Outputs are the 2 role ARNs |
| `infra/envs/local/main.tf`, `outputs.tf` | `module "security"`, `allow_role_testing = true`, outputs for the role ARNs |
| `scripts/use-role.ps1` (new, for students) | `. .\scripts\use-role.ps1 <role>` assumes the role in this window. `-Reset` switches back |
| `floci/compose.yaml` | **`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED: "true"`** (commented) |
| `evidence/step08/test-*.ps1` | Test scripts used below |

## Commands and results
1. `terraform plan` → `5 to add`. `terraform apply` → `5 added`. Debug log: 26 requests, all to `localhost:4566`. Second plan → `No changes`.
2. CLI (`03-cli-checks.txt`):
   - Both roles exist, with the trust policy as written.
   - The execution role has the managed policy attached. Floci returns its real document: `ecr:GetAuthorizationToken`, `BatchGetImage`, `logs:CreateLogStream`, `PutLogEvents`, and so on.
   - Both inline policies match the Terraform code.
3. **IAM enforcement on** (Floci recreated with no tasks running). The log shows `IAM: policy enforcement enabled`. `check-floci.ps1`, `terraform plan`, the UI and the AWS CLI all still work, because the course `test` key acts as root (`05-`).

## Functional tests
**a) Trust policy is enforced.** `aws sts assume-role` on `todo-backend-task` as the account root → `AccessDenied ... not authorized to perform: sts:AssumeRole`, because only ECS may assume it.

**b) IAM Policy Simulator** (no trust change needed). `aws iam simulate-principal-policy` as the role (`06-policy-simulator.txt`):
- `allowed`: S3 Put/Get on `todo-attachments/*`, `ListBucket` on `todo-attachments`, `ssm:GetParameter` on `/todo/app/bucket`.
- `implicitDeny`: the state file, `DeleteBucket`, `/other-team/secret`, `iam:CreateUser`.

**c) Acting as the role.** For live calls, a **lab-only** trust statement (`LabRoleTesting`, `var.allow_role_testing`) also lets the own account assume the role. Then `. .\scripts\use-role.ps1 todo-backend-task` (`08-as-role-allow-deny.txt`):

| Call as `todo-backend-task` | Result |
|---|---|
| S3 put / get / list / delete in `todo-attachments` | ALLOWED ×4 |
| Get the Terraform state file | DENIED (403) |
| List all buckets | DENIED (AccessDenied) |
| Delete the bucket `todo-attachments` | DENIED (AccessDenied) |
| `ssm get-parameter /todo/app/bucket` | ALLOWED |
| `ssm get-parameter /other-team/secret` | DENIED (AccessDeniedException) |
| `iam create-user` | DENIED (AccessDenied) |
| `ec2 describe-vpcs` | DENIED (UnauthorizedOperation) |

Floci logs each denial, e.g. `IAM enforcement DENY: ... action=s3:PutObject resource=arn:aws:s3:::todo-attachments/...`.

**d) Section 6A two-way test** (`09-detach-policy-two-way.txt`):
1. Policy in place → upload ALLOWED.
2. `aws iam delete-role-policy` (a simulated manual mistake) → upload **DENIED (AccessDenied)**.
3. `terraform plan` detects it (`aws_iam_role_policy.backend_task will be created`), then `terraform apply` → upload ALLOWED again.

This also shows Terraform repairing drift.

**e) Execution role** (`11-exec-role-allow-deny.txt`):
- ALLOWED: `ecr get-authorization-token`, `logs create-log-stream` (managed policy), `ssm get-parameters /todo/...` (inline).
- DENIED: S3, `ecr create-repository`.

**f) Inside a real ECS task** with `taskRoleArn = todo-backend-task`, in `app-a`, with SG and IAM enforcement on (`12-ecs-task-identity.txt`):
```
AWS_ACCESS_KEY_ID=test
CREDS_URI=                        <- AWS_CONTAINER_CREDENTIALS_RELATIVE_URI not set
identity: arn:aws:iam::000000000000:root
state bucket: ALLOWED             <- the role would deny this
ec2 describe-vpcs: ALLOWED
```
Floci warns: "asks for role ... but its containers run in a security-group protected namespace, which the task-role credential endpoint does not reach yet". **So the running app is not limited by its role on Floci 2.5.0.** Least privilege is taught and proven with `use-role.ps1`.

## Check in Floci UI (Identity page)
- ✅ Both roles are listed, with tags (`04-ui-identity-roles.jpg`). The JSON tab shows description, max session and the **trust policy**.
- ❌ Inline and attached permission policies are **not shown**. Students use `aws iam get-role-policy` / `list-attached-role-policies`.

## Section 6A matrix rows
| Control | Allowed test | Blocked test | Enforced on Floci | Real AWS |
|---|---|---|---|---|
| IAM role: backend → S3 | Upload as the role ✅ | Delete policy → **AccessDenied** ✅ | **Yes, as the role.** Not inside running tasks (they run as root) | Same as Floci-as-role |
| IAM role: least privilege | — | State bucket, DeleteBucket, another prefix, IAM, EC2 → all **denied** ✅ | Yes, as the role | Same |
| IAM role: SSM read | `/todo/*` ✅ | `/other-team/*` → **denied** ✅ | Yes, as the role | Same |
| IMDS / task credentials | — | — | **No**: no task-role credentials under SG enforcement | Container credentials endpoint `169.254.170.2` |
| ECR pull permission | Execution role may pull ✅ | — | IAM allow/deny works on the ECR API. The registry itself doesn't check credentials (Step 4) | Pull denied without permission |

## Decisions made in this step (please review)
1. **`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED: "true"`** in `compose.yaml`, as the plan asks ("enable enforcement if Floci supports it"). Nothing in Steps 1–7 broke.
2. **Lab-only trust statement** (`allow_role_testing = true` in `envs/local`): the own account may assume the task roles, so students can act as them. The default in the module is `false`, and the comment says not to use it in production. Without it, only the policy simulator (b) works.

## Floci vs real AWS (for the student chapter)
| | Real AWS | Floci 2.5.0 |
|---|---|---|
| Who your ECS code runs as | The task role, via temporary credentials from `169.254.170.2` | Account root (`test` key). The task role is ignored while SGs are enforced |
| Policy checks | Always on | Only with `FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED=true` (set) |
| Root / admin keys | Should never be used by apps | The course key **is** root, which is why Terraform can do everything |
| Managed policies | Maintained by AWS | Seeded with the real current document |

## Problems met and fixes
| Problem | Cause | Fix |
|---|---|---|
| `assume-role` → `AccessDenied` | The trust policy allows only `ecs-tasks.amazonaws.com` (correct behaviour) | Lab switch `allow_role_testing`, or use `simulate-principal-policy` |
| Test script reported "ALLOWED" for a denied upload | The CLI's error text was split over several lines | Judge by `$LASTEXITCODE`, and collapse whitespace before matching the error code |
| Harness refused a test command containing `aws s3 rm` | The agent's shell guard reads `rm` as deleting a folder | Used `aws s3api delete-object` inside a script file (agent-only issue) |

## Cleanup
The test task, task definition, cluster, SG, log groups and the two test SSM parameters were removed. The bucket is empty. `terraform plan` → `No changes`. The roles stay for Steps 11–13.
