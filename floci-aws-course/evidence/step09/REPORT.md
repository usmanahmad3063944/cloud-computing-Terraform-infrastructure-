# Step 09: Security groups

**Date:** 2026-11-27
**Status:** PASS with documented limits.
- The four tier security groups are built with Terraform.
- Every rule is **proven both ways** between running ECS tasks: 5 of 5 probes pass, and the toggle passes in both directions.
- **Limits:**
  - Rules whose source is the real ALB are not enforced by Floci. They are tested in Step 13 and flagged there.
  - The Floci UI shows SG-reference sources as "—".
  - `describe-security-group-rules` lists a ghost egress rule ID.

**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4

## Goal
Create one security group per tier and chain them so each tier only accepts traffic from the tier in front of it:

```
internet ──80──▶ todo-sg-alb ──80──▶ todo-sg-frontend
                      └──8000──▶ todo-sg-backend ──5432──▶ todo-sg-db
```

## Why
Security groups are the main network control students will use on AWS. Referencing another **security group** instead of an IP range means "only tasks that wear that SG". This keeps rules correct when task IPs change, which happens on every ECS deploy.

## Docs checked
- Floci EC2/VPC and ECS: SG enforcement for awsvpc tasks needs `FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED` (on since Step 4).
- AWS provider 6.74.0:
  - `aws_security_group`, `aws_vpc_security_group_ingress_rule`, `aws_vpc_security_group_egress_rule`. These are the current recommended rule resources; inline rules and `aws_security_group_rule` are discouraged.
  - Note from the provider docs: Terraform removes AWS's default allow-all egress rule. That is why `sgs.tf` writes the egress rule explicitly.

## Files
| File | What it holds |
|---|---|
| `infra/modules/security/sgs.tf` (new) | 4 groups. Ingress: alb 80 from `0.0.0.0/0`; frontend 80 from sg-alb; backend `var.backend_port` (8000) from sg-alb; db 5432 from sg-backend (`count` on `db_allow_backend`). Egress: all-out on each group via `for_each` |
| `infra/modules/security/variables.tf` | `vpc_id`, `backend_port` (8000), `db_allow_backend` (true) |
| `infra/modules/security/outputs.tf`, `infra/envs/local/outputs.tf` | `security_group_ids` (alb, frontend, backend, db) |
| `infra/envs/local/main.tf`, `variables.tf` | Passes `vpc_id` and the `db_allow_backend` test switch |
| `evidence/step09/setup-targets.ps1`, `run-probes.ps1`, `cleanup.ps1` | Temporary test harness (CLI only, not part of the course infra) |

## Commands and results
1. **Terraform** (`01-plan.txt`, `02-apply.txt`, `tf-debug-apply.log`):
   - `plan` → `12 to add`; `apply` → `12 added`.
   - The debug log has only `localhost:4566` endpoints (53 matches).
   - A second `plan` → `No changes`.
2. **CLI** (`03-cli-checks.txt`): every group and rule matches the diagram above. Each group has exactly one effective all-out egress rule.
3. **Functional tests** (`06`–`08`):
   - Setup:
     - Cloud Map namespace `todo.local` in todo-vpc.
     - Postgres task with **todo-sg-db** in db-a (`db.todo.local`).
     - Stand-in backend (`python -m http.server 8000`) with **todo-sg-backend** in app-a (`backend.todo.local`).
   - Each probe is an alpine task in app-b wearing one Terraform SG. It runs `nc -z` 4 times and logs ALLOWED or BLOCKED to CloudWatch Logs.

### Section 6A results
| # | From (SG) | To | Expected | Got | Result |
|---|---|---|---|---|---|
| 1 | todo-sg-backend | db.todo.local:5432 | ALLOW | ALLOW (4/4) | PASS |
| 2 | todo-sg-frontend | db.todo.local:5432 | BLOCK | BLOCK (4/4) | PASS |
| 3 | todo-sg-frontend | backend.todo.local:8000 | BLOCK | BLOCK (4/4) | PASS |
| 4 | todo-sg-alb | backend.todo.local:8000 | ALLOW | ALLOW (4/4) | PASS |
| 5 | todo-sg-alb | db.todo.local:5432 | BLOCK | BLOCK (4/4) | PASS |
| 6 | todo-sg-backend, after `terraform apply -var=db_allow_backend=false` (1 destroyed) | db.todo.local:5432 | BLOCK | BLOCK (4/4) | PASS |
| 7 | todo-sg-backend, after a plain `terraform apply` (1 added) | db.todo.local:5432 | ALLOW | ALLOW (4/4) | PASS |

Rows 6–7 show that one Terraform change flips live traffic both ways, without restarting any task.

4. **UI** (Floci UI 0.8.0):
   - `05-ui-sg-db.jpg`: EC2 → Security Groups → `todo-sg-db` shows inbound TCP 5432 and outbound All `0.0.0.0/0`.
   - `09-ui-logs-toggle.jpg`: CloudWatch Logs → `/step09/tasks` → Insights query shows `todo-sg-backend -> db.todo.local:5432 BLOCKED`, then `ALLOWED` after the rule came back. This is the student-visible proof.
5. **Cleanup** (`10-cleanup.txt`, without restarting Floci):
   - Services, tasks, Cloud Map, task definitions, cluster and log group are all removed.
   - 0 task containers are left. The only ENI left in the VPC is the NAT gateway's.
   - `terraform plan` → `No changes`.

## Findings and limits (for the course notes)
1. **ALB-sourced rules are not enforced by Floci.** The Floci ALB proxy ignores SGs and fails open (Step 4). The rows above used a task wearing `todo-sg-alb` to stand in for the ALB. In Step 13 the real ALB → frontend/backend path will work, but blocking it by removing a rule will **not** be visible. Students should be told this.
2. **The UI shows SG-reference sources as "—".** On `todo-sg-db` the 5432 rule's source is blank in Floci UI 0.8.0. The CLI shows it correctly (`UserIdGroupPairs` → sg-backend). Course text should point students to `aws ec2 describe-security-groups` for the source.
3. **Ghost egress rule ID (Floci display bug)** (`04-egress-duplicate-repro.txt`):
   - After Terraform revokes the default egress rule, `describe-security-group-rules` still lists its old ID next to the new one.
   - `describe-security-groups` shows exactly 1 permission, and traffic matches that.
   - Not a Terraform bug: the provider correctly sent `RevokeSecurityGroupEgress`.
4. **Logs Insights filtering fails in Floci.** `filter @message like /…/` and `like "…"` both return "Failed". Plain `fields | sort | limit` works. The course should use the plain query, or `aws logs filter-log-events --filter-pattern BLOCKED`. That command was checked on Floci: it returned only the BLOCKED line.

## Next
- **Step 9b (EC2 lab)** needs `db.todo.local`, so it fits best after Step 11.
- Next in order is **Step 10** per `PLAN-ECS.md`.
