# Student guide Part 2: how it was verified

Guide: `docs/student-guide/deploy-the-app/` (README + chapters 10–21).

> **Renumbered later the same day:** Part 1 gained chapters 10–13, so Part 2's chapters are now **14–25** (add 4 to every chapter number in this report and in `out/`). The code didn't change: `rebuild.sh 25` rebuilt `labs/todo-app` from the renumbered chapters, it matched `infra/` file for file, and `terraform plan` on the running stack showed no changes. Date: 2026-11-29. Floci 2.5.0, Floci UI 0.8.0, Terraform 1.17.2, AWS provider 6.74.0.

## Method

1. Floci data wiped (`docker compose down -v`, approved by the instructor), then started again with the fixed address `172.30.0.10`.
2. For each chapter: `rebuild.sh <n>` formats every `hcl` block in the chapters (`fmt_blocks.py`) and rebuilds `labs/todo-app` **only from the code in chapters 10..n** (`extract_code.py`), then checks `terraform fmt`. The commands the chapter shows were run in PowerShell from `labs\todo-app\envs\local`, with output saved in `out/<chapter>-*.txt`.
3. `fill_outputs.py` puts the real output into each chapter's `<!--OUT:name-->` markers (snippet files `out/<chapter>-snippets.txt`). Nothing in the output blocks was typed by hand, except that `...` marks cut lines. The two EFS mount-target addresses in chapter 17 were relabelled from `db["subnet-…"]` to `db["db-a"]`/`db["db-b"]` after the fix below. Chapter 21's fresh apply shows these exact keys.
4. After each chapter, `terraform plan` showed no changes.
5. All credentials came from temporary files holding only a dummy `[floci]` profile (`AWS_SHARED_CREDENTIALS_FILE`/`AWS_CONFIG_FILE`). The real `~/.aws` was never used.

## Results

| Ch | Resources added | Proven |
|---|---|---|
| 10 | bootstrap 4 | Remote state in S3 with a lock file; `prevent_destroy` stops `destroy` |
| 11 | 18 | VPC, 6 subnets, IGW, NAT, routes; variable validation refuses bad input |
| 12 | 1 | NACL rules and associations; DENY switch on and off (stored, not enforced on Floci) |
| 13 | 5 | Anonymous read refused, signed read allowed, Block Public Access |
| 14 | 5 | `use-role.ps1`: allowed and denied calls; drift found and repaired |
| 15 | 16 | SGs per tier; the `/32` validation refuses `172.30.0.0/24` |
| 16 | 4 | Images built (way B), pushed, immutable tag refused |
| 17 | 10 | DB task running, `db.todo.local` resolves, password only in SSM, restart keeps data ("Skipping initialization") |
| 18 | 5 | 503 with no targets, path rules |
| 19 | 7 | Targets healthy; **smoke test 27/27**; sign-up and a todo in the browser; `sg-probe.ps1` frontend→backend BLOCKED, backend→db ALLOWED; turning the rule off blocks new connections (stateful) |
| 20 | 6 (+3 rules) | User data ran; HTTPS out ALLOWED, HTTP out BLOCKED → ALLOWED with the rule; Postgres to sg-db BLOCKED with the egress rule, and still BLOCKED with the sg-db ingress rule (Floci limit, documented); module off destroys 9 |
| 21 | — | `destroy` 71 resources; no VPC, SG, ENI or task container left; state bucket kept. **Rebuild from scratch** (services at 0, push, apply) → 71 added, smoke 27/27 |

The chapters' resources add up to 71, the number `destroy` and the fresh rebuild report.

## Problems found and fixed while writing

| Problem | Fix |
|---|---|
| `for_each = toset(var.subnet_ids)` (EFS mount targets) failed on a fresh apply: the IDs aren't known at plan time. Never seen chapter by chapter because the subnets already existed | The database module now takes a `map(string)` with static keys (`db-a`, `db-b`); the service uses `values(...)`. Chapter 17 explains why |
| Chapter 20 exercise 2 needs `sg-db` and a running database | The EC2 lab moved after the services (chapter 20); chapter references renumbered |
| Proving SGs used to need `docker exec` | New `scripts/sg-probe.ps1`: a one-off ECS task wearing the source tier's SG, result read from CloudWatch Logs |
| Smoke test straight after scaling up gave 502s | Chapter 21.3 waits for `healthy` targets first |
| User data on Floci takes 2–3 minutes (not 1–2) | Chapter 20 says so, in the text and the troubleshooting table |
| PowerShell output files had a BOM that ended up in chapter 19 | Removed; `fill_outputs` snippets are checked for U+FEFF |

## GHCR images (chapter 16, way A)

Tag `v1.0.0` ran `.github/workflows/publish-images.yml` (run 46219890835, both jobs succeeded). It published:

- `ghcr.io/saadirfan41/todo-backend:1.0.0` (`sha256:c99916ea…`, amd64)
- `ghcr.io/saadirfan41/todo-frontend:1.0.0` (`sha256:69e5d551…`, amd64)

Checks:

- Both images pulled **without logging in** (empty Docker config), so they are public.
- Pushed to Floci ECR, the digests were the same.
- The running services moved to these images (as tag `1.0.0-ghcr`): both targets healthy, **smoke test 27/27**.
- Then back to `1.0.0` and the test tag deleted. Plan: no changes; smoke 27/27.

Output: `out/ghcr-*.txt`.

## Instructor stack

`infra/` was overwritten with the guide's code (the two now match exactly: `diff -rq` with only lock and state files excluded). It uses the same state key as the student project, so it now manages the running stack: `terraform plan` in `infra/bootstrap` and `infra/envs/local` → **No changes**. http://localhost:8080 serves the app (smoke 27/27). Dropped from `infra/`: the unused outputs `network.app_subnet_ids`/`db_subnet_ids`/`public_subnet_ids` and `database.service_name`, and the provider endpoints for autoscaling, cloudwatch, dynamodb, rds, route53 and sns. Add them back with the later steps that use them.

`labs/todo-app` is empty again except for a README: students create the files.

## Not verified

- On real AWS, the "both sides" exercise (chapter 20) should show ALLOWED with `ec2_lab_db_allows_lab=true`. It can't be shown on Floci.

## Regenerate

From the repository root (Git Bash): `bash evidence/part2-guide/rebuild.sh 21` writes the full student project into `labs/todo-app` again.
