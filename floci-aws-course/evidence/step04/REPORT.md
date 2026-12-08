# Step 04 — Spike: what can EC2 (and ECS) really do on Floci? (instructor-only gating step)

**Date:** 2026-11-26 (rewritten after the instructor's "no hacks, students must see it working" direction)
**Status:** BLOCKED on an instructor decision (D3/D4). Nothing in the course design has been changed.
**Versions:** Floci 2.5.0 (still the latest release on 2026-11-26), Floci UI 0.8.0, AWS CLI 2.42.4, Docker Desktop engine 29.9.2 (WSL2 backend)

## The goal we tested against
Students must not edit things inside containers or apply workarounds. They write Terraform, then **see** in Floci UI and in the browser that the services work and that **their security groups allow and block traffic**.

## Docs re-checked (2026-11-26)
- https://floci.io/floci/services/ec2/: execution model, SG enforcement, port publishing, user data, IMDS
- https://floci.io/floci/services/ecs/, https://floci.io/floci/services/elbv2/, https://floci.io/floci/services/ecr/

What the docs promise:
- An EC2 instance is a Docker container. With SG enforcement ON it runs **unprivileged** inside a Floci-protected network namespace (nftables).
- With enforcement ON, a port is published to the laptop only for a rule that opens it to `0.0.0.0/0`.
- The ELB proxy runs inside the Floci container. Security groups on the ALB are **stored but not evaluated**. When no target is healthy, the proxy **fails open** to all registered targets.
- ECS `awsvpc` tasks get an ENI, and SG enforcement applies to them.

## Part A — Docker inside EC2 (the original D3/D4 design)
| | Enforcement ON | Enforcement OFF |
|---|---|---|
| Docker runs inside the instance | ❌ impossible: `unshare: operation not permitted` (no namespaces) | ⚠️ only with workarounds: `--storage-driver=vfs`, an `/etc/hosts` line for ECR, `--insecure-registry` |
| SGs enforced | (n/a) | ❌ stored only |

**Verdict:** Docker-in-EC2 needs workarounds students would have to copy without understanding them, and it cannot show SGs working. **It does not meet the goal.** The old details are in `on-*.log` / `off-*` files in this folder.

## Part B — Clean EC2, no Docker (enforcement ON)
User data is plain AL2023 (`verify-on/user-data-web.sh`: `dnf install -y nginx`, write a page, start nginx). No workarounds.

| Check | Result |
|---|---|
| Instance `running`, user data runs | ✅ |
| SSM Run Command (`AWS-RunShellScript`) | ✅ we use this to run `curl` from one instance to another |
| SSH port on the laptop (2200+) | ✅ |
| App port 80 published to the laptop (rule `0.0.0.0/0`) | ❌ not published, contrary to the docs |
| Reach the web instance at its **reported private IP** (`172.31.32.10`, shown in UI/CLI) | ❌ timeout |
| IMDS / instance-role credentials | ❌ `Could not start link-local IMDS proxy ... 404` for every instance |
| ALB → EC2 instance target | ❌ `Target.Timeout`, browser gets 504 |
| **SG allow/block between instances** (via the hidden Docker bridge IP 172.17.0.x) | ✅ works and updates live: rule `0.0.0.0/0` → 200, revoke → blocked, allow source SG `verify-client` → 200 |

`FLOCI_SERVICES_EC2_VPC_NETWORKS_ENABLED=false` was tried as a fix and changed nothing, so it was removed again.

**Verdict:** the firewall itself is real, but students can only see it on an internal address that AWS never reports to them, the app cannot be opened in the browser, and instance roles don't work. **It does not meet the goal.**

## Part C — ECS (enforcement ON), for comparison only
| Check | Result |
|---|---|
| `run-task` awsvpc task runs, ENI `172.31.32.12` | ✅ |
| ALB IP target registered by hand at the ENI IP | ❌ 504 (same unreachable-address problem) |
| **ECS service with `--load-balancers`** | ✅ Floci registers the task at a reachable address, target healthy, **Windows → `localhost:8080` → ALB → ECS task = 200** |
| Task SG, no inbound rule at all | ❌ still healthy, browser 200: **SG not applied to ALB→task traffic** |
| Task SG allows only the ALB's SG (the standard real-AWS pattern) | ❌ target **unhealthy** (`Target.Timeout`), yet the browser still got 200 because the ALB fails open |

**Verdict:** the app path works end to end on ECS with no workarounds, but the **ALB→task security-group lesson behaves wrongly** (an "empty" SG lets traffic in, and the correct rule breaks health checks).

## Bottom line
With Floci 2.5.0 on Docker Desktop, **no compute option shows security groups working on the paths students actually use** (laptop → ALB → app → database). The firewall works only between instances/tasks on hidden Docker addresses. These look like Floci bugs, not configuration mistakes:
1. EC2 port publishing under enforcement fails even for `0.0.0.0/0`.
2. IMDS fails under enforcement.
3. Reported private IPs are not routable.
4. ALB → EC2 times out. ALB → ECS task ignores the task SG (and the correct rule breaks health checks).

## Options for the instructor
| Option | What students see | Honest cost |
|---|---|---|
| **1. ECS + ALB, enforcement ON** | App opens in the browser. ECS, ALB, target groups, ECR, SGs all visible in UI. No workarounds | Changes D3/D4 (EC2 → ECS, Postgres as an ECS task). ALB→task SG tests must be marked "not enforced on Floci". Task→DB SG blocking still to be verified |
| **2. Split teaching** | App on ECS (as 1) **plus** a short EC2 lab: two instances, students change an SG in Terraform and watch `curl` go 200 → blocked → 200 via SSM Run Command | The EC2 lab uses an internal address the guide must explain once. Still a D4 change for the app |
| **3. EC2, enforcement OFF, plain user data** | Keeps EC2. Ports published to the laptop (30000+), IMDS works | **SGs are only stored, never enforced.** Fails the "see SGs in action" goal |
| **4. Report bugs to Floci and wait** | Possibly the original design later | Unknown timeline. Needs your permission to post on GitHub |

Options 1–3 can be combined with 4.

## Cleanup (first round)
All verification resources were deleted (2 instances, ECS service/cluster/task definition, ALB, 2 target groups, 4 SGs, IAM role and instance profile). Only the default SG and Floci's `floci-aws-ec2-volume-helper` remain. Floci was recreated with the original `compose.yaml` settings and `check-floci.ps1` passes.

---

## Part D — Instructor chose option 2 ("split teaching"). Follow-up spike (2026-11-26)
Files: `ecs-spike/` (task definitions, SSM parameter files, `ids.txt`, `docker-stats.txt`). Everything below was done with plain AWS CLI calls (no editing inside containers), so Terraform can do the same.

### Compose changes (all documented settings, commented in `floci/compose.yaml`)
| Setting | Why |
|---|---|
| `FLOCI_SERVICES_ECR_URI_STYLE: path` | `repositoryUri` becomes `localhost:4566/000000000000/us-east-1/<repo>`. The same address works for `docker push` from Windows **and** for ECS tasks pulling. The default (`*.dkr.ecr.us-east-1.localhost`) failed in the task: `lookup ... no such host` |
| `FLOCI_SERVICES_ECS_TASK_ROLE_CREDENTIALS_ENABLED: "true"` + `FLOCI_SERVICES_ECS_DOCKER_NETWORK: floci_default` | Needed for task roles per docs. See the result below |

### Results (SG enforcement ON)
| Check | Result |
|---|---|
| Postgres as an ECS service (`postgres:16-alpine`, awsvpc) | ✅ running, logs in CloudWatch Logs |
| Service discovery: Cloud Map private DNS namespace `todo.local`, service `db` | ✅ tasks **and EC2 instances** resolve `db.todo.local` → reachable address. Shown in Floci UI as a Route 53 private zone |
| **Task → task SG**: db SG allows 5432 only from `spike-backend` | ✅ probe task in `spike-backend` → **ALLOWED** (6/6). Probe in `spike-frontend` → **BLOCKED** (6/6) |
| **Live rule change**: add "5432 from spike-frontend", then revoke it | ✅ ALLOWED (t=1…8) → revoke at 19:01:25 → BLOCKED from 19:01:28. Seen in Floci UI → CloudWatch Logs (`10-ui-logs-sg-flip-allowed-blocked.jpg`) |
| Image from Floci ECR in a task definition (path URI) | ✅ pulled and ran |
| Backend task calls S3 | ✅ `aws s3 ls` from the task listed the bucket (Floci injects `AWS_ENDPOINT_URL` + dummy keys) |
| Task role credentials | ❌ Floci log: *"its containers run in a security-group protected namespace, which the task-role credential endpoint does not reach yet"*. Tasks still reach AWS APIs with the injected keys, but "remove the task-role permission → blocked" cannot be shown |
| Postgres data on EFS (`efsVolumeConfiguration`) survives task replacement | ✅ row written, db task stopped, service started a new one, row read back |
| EC2 → ECS db by `db.todo.local`, db SG allows the **EC2 instance's SG** | ❌ still BLOCKED. The nftables rule uses the instance's reported 172.31.x address, but packets come from 172.18.x |
| EC2 → ECS db, db SG allows a **CIDR** (`172.16.0.0/12`) | ✅ ALLOWED (so CIDR rules work for EC2 sources, SG-reference rules don't) |
| EC2 → EC2 by private IP or private DNS name | ❌ timeout (same as Part B) |
| Floci UI | ✅ ECS cluster/tasks (`11-ui-ecs-cluster.jpg`), SGs with rules (`12-ui-sg-db-rule.jpg`, but a source-SG shows as "—"), CloudWatch Logs streams, S3, ECR, Route 53 zone. ❌ No EFS page. Logs Insights `filter ... like /A|B/` → "Failed" |

### New Floci problem found: ENIs orphaned by a Floci restart
Floci was restarted (compose change) while 5 tasks were running. Their ENIs stay `in-use` forever: `delete-network-interface` → "currently in use", there is no attachment to detach, and another restart doesn't clear them. So their 3 SGs can't be deleted (`DependencyViolation`). Tasks started after the restart cleaned up normally.
- **Classroom risk:** a laptop reboot with tasks running → `terraform destroy` fails on the SGs.
- **Guide rule:** scale services to 0 (or `terraform destroy`) before stopping Floci. Recovery: `docker compose down -v` (wipes all Floci state).
- Leftovers now: SGs `spike-db`, `spike-backend`, `spike-frontend` + 5 orphaned ENIs. Everything else was deleted.

### What this means for the EC2 lab
- SG lessons work **properly on ECS**: SG-to-SG references, live allow/block, results visible in Floci UI → CloudWatch Logs.
- An EC2 SG demo can only use **CIDR rules** (EC2 → `db.todo.local`), not "allow traffic from SG X". EC2 → EC2 cannot be shown cleanly.
- Proposed EC2 lab: launch with Terraform, user data, tags, SSM Run Command, attach an SG, plus one CIDR/port demo (no rule → BLOCKED, CIDR rule → ALLOWED) against the ECS database. **Waiting for the instructor's OK.**

Memory during the spike (`ecs-spike/docker-stats.txt`): Floci + UI + db task + 2 EC2 instances + probes all ran at once without issue.
