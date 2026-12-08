# Plan Steps 5–17 after the "split teaching" decision (D3/D4, 2026-11-26)

The original agent plan assumed the app runs on EC2. After Step 4 the app runs on **ECS** and EC2 gets a short lab of its own (see `DECISIONS.md`). This file lists what changes in each remaining step. Anything not mentioned stays as in the original plan. Every item still needs the three checks: CLI/Terraform, visible in Floci UI, and a functional test.

## Target architecture (new)
```
Browser -> http://localhost:8080 -> ALB (public subnets) :80
    -> default        -> ECS service todo-frontend (nginx + React, :80)   [awsvpc, sg-frontend]
    -> /api/*         -> ECS service todo-backend  (FastAPI, :8000)       [awsvpc, sg-backend]
          -> db.todo.local:5432 -> ECS service todo-db (Postgres, EFS volume) [awsvpc, sg-db]
          -> S3 bucket todo-attachments
Images: GHCR -> Floci ECR (path-style URI) -> ECS task definitions
Service discovery: Cloud Map private DNS namespace todo.local (shows as a Route 53 zone in the UI)
Secrets: SSM Parameter Store -> task definition "secrets"     Logs: awslogs -> CloudWatch Logs
```

## Step-by-step changes
| Step | Original | Now | Must verify first |
|---|---|---|---|
| 5 Network | VPC 10.0.0.0/16, 6 subnets, IGW, NAT, route tables | Same | ECS tasks, Cloud Map and SG enforcement in a **custom VPC** (Step 4 used the default VPC) |
| 6 NACLs | `nacl-db`, deny test from the backend | Same idea. The deny test runs from a backend **task**, and the result shows in CloudWatch Logs | — |
| 7 S3 | State bucket + attachments bucket | Unchanged | — |
| 8 IAM | EC2 instance role + IMDS credentials | **ECS task role** (S3 + SSM) and **task execution role** (ECR pull, logs, secrets). Floci 2.5.0 doesn't deliver task-role credentials under SG enforcement, so "detach policy → 403" tests are recorded as "not enforced on Floci" | Whether IAM enforcement (`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED`) changes anything for tasks |
| 9 Security groups | 4 SGs, proven with EC2 | Same 4 SGs, proven with **probe tasks** whose ALLOWED/BLOCKED results show in CloudWatch Logs (verified in Step 4). `sg-alb` and ALB→task rules are marked "not enforced on Floci" | — |
| 9b **EC2 lab (new)** | — | **Done (Step 9b).** Terraform: one AL2023 instance (AMI from the public SSM parameter) with user data, tags, instance profile, SG `todo-sg-lab`. SSM Run Command via `scripts/ec2-lab-check.ps1`. **Egress lab** (decision 2026-11-27): HTTP out none → BLOCKED, rule → ALLOWED; Postgres out to sg-db stays BLOCKED because sg-db doesn't allow the instance | Done: in the custom VPC, ingress rules from EC2 sources never match on Floci; egress rules do |
| 10 ECR | Push to Floci ECR, EC2 pulls | Push to `localhost:4566/000000000000/us-east-1/<repo>`. Task definitions use `aws_ecr_repository.repository_url` directly | — |
| 11 Database | Postgres container on EC2 + data volume | `todo-db` ECS service, EFS volume, Cloud Map name `db.todo.local`, password from SSM SecureString via task `secrets` | Task `secrets` from SSM under Floci |
| 12 Backend | Launch template + user data | `todo-backend` task definition and service, env from SSM, logs to CloudWatch | — |
| 13 Frontend + ALB | EC2 targets | ECS services with `load_balancer` blocks (target type `ip`). Path rule `/api/*`. ALB listener published as `localhost:8080` (compose) | Two target groups and a path rule on one listener. Floci runs the ALB inside its container, so each tier also gets one rule marked "FLOCI ONLY" from Floci's fixed address `172.30.0.10/32` (DECISIONS 2026-11-29). Verified 2026-11-29: 27/27 smoke checks, SGs both ways (`evidence/step12-13/REPORT.md`) |
| 14 Auto Scaling | EC2 Auto Scaling group | **Application Auto Scaling** on the backend ECS service (desired count) | Whether Floci scales ECS services from an alarm |
| 15 Observability | Log groups, alarm → SNS, Run Command | Same. Logs come from `awslogs`. Run Command only in the EC2 lab | — |
| 16 Teardown | `terraform destroy` | Same. **Rule:** destroy (or scale services to 0) before stopping Floci. A Floci restart with tasks running leaves ENIs that block SG deletion. Recovery: `docker compose down -v` | — |
| 17 Guide | — | Unchanged. Add "Floci vs real AWS" boxes for every limitation in Step 4 Part D | — |

## Section 6A matrix: expected on Floci 2.5.0
| Control | Expected |
|---|---|
| sg-alb inbound 80 | Not enforced (the ALB proxy ignores SGs) |
| sg-frontend / sg-backend from sg-alb | Not enforced. The correct rule even marks targets unhealthy (the ALB fails open), so the rule teaches the concept only |
| sg-db 5432 from sg-backend / other callers refused | **Enforced** (verified) |
| sg-backend direct access from frontend task | Likely enforced (same mechanism), to verify in Step 9 |
| NACLs | Not enforced (docs) |
| EC2 SG egress (instance's own group) | **Enforced** (Step 9b): CIDR, port and SG-reference egress rules all match, both ways (8/8) |
| Ingress on another SG from an EC2 source | **Not matched** (Step 9b): subnet CIDR, /32 and SG reference stay BLOCKED; only `0.0.0.0/0` (or the hidden Docker range) allows |
| IAM role policies (least privilege, detach → 403) | **Enforced** with `FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED=true`, when acting as the role (`scripts/use-role.ps1`, Step 8). **Not** inside running ECS tasks: they run as account root with Floci's test key, because task-role credentials aren't delivered under SG enforcement |
| ECR pull permission | Not enforced (the registry doesn't check credentials; a wrong `docker login` password also succeeds, Step 10) |
| ECR IMMUTABLE tags | **Enforced** (Step 10): pushing a different image over an existing tag is rejected, a new tag is accepted |
| ECR lifecycle policy | Stored and shown, **expiry not performed** (Step 10: sweep never ran, `lastEvaluatedAt` stays empty) |
| ECR scan on push | Stored and shown, no scan (`StartImageScan` → UnsupportedOperation) |
| S3 block public access | **Enforced** with `FLOCI_SERVICES_S3_ENFORCE_AUTH=true` (Step 7): anonymous GET → 403, public policy without BPA → 200, BPA on → 403. Without that setting every anonymous read succeeds |
| SSM SecureString → task `secrets` | **Works** (Step 11): task gets the value, the task definition holds only the ARN, a missing parameter stops the task (`ResourceInitializationError`), wrong password → `password authentication failed`. Terraform `value_wo` keeps it out of state |
| Execution role needs `ssm:GetParameters` for secrets | **Not enforced** (Step 11): a role without it still starts the task |
| EFS mount target SG (2049 from sg-db) | Stored, **not enforced** (Floci backs EFS with a local Docker volume, no NFS) |
| Container `healthCheck` | Stored, **not run** (health stays UNKNOWN) |
| App auth | To test in its step |

## Not done yet: Phase A (Section 4A of the plan)
The plan has the agent build the app (React + nginx, FastAPI + SQLModel, Dockerfiles with every line commented) and the instructor publish the images to GHCR (D8). That work hasn't started. Step 10 depends on it. It can happen in parallel with Steps 5–9.
